# NSD DNSSEC {#module-services-nsd-dnssec}

- [NSD DNSSEC {#module-services-nsd-dnssec}](#nsd-dnssec-module-services-nsd-dnssec)
  - [Air-Gapped Environment](#air-gapped-environment)
  - [Keys](#keys)
  - [Operation](#operation)
    - [Initial Setup](#initial-setup)
    - [Yearly Session](#yearly-session)
      - [Optional ZSK Rollover](#optional-zsk-rollover)
  - [Algorithm Rollover](#algorithm-rollover)
  - [Emergencies](#emergencies)
    - [Name server lost, or active ZSK lost or compromised.](#name-server-lost-or-active-zsk-lost-or-compromised)
    - [Backup medium lost or stolen.](#backup-medium-lost-or-stolen)
    - [KSK compromised, or all copies lost.](#ksk-compromised-or-all-copies-lost)
  - [Known Risks and Limitations](#known-risks-and-limitations)


## Air-Gapped Environment

> [!NOTE]
> Backup tools like Restic store absolute paths, so a fixed working directory, `/dev/shm/dnssec` (tmpfs), makes restores land in the same place.

> [!IMPORTANT]
> The machine must be powered off at the end of every key session.

Add to the system:

```nix
{pkgs, ...}: {
    environment.systemPackages = with pkgs; (
      [
        nsd-dnssec-ksk
        ldns.examples
      ] 
      ++ /* Backup Tools */ [
         restic
      ]
   );
}
```


## Keys

| Key                         | Where it lives                                                                                                                                           | Role                                                                                                                             |
| --------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------- |
| **KSK**                     | Stored in encrypted backups, handled in RAM in an [air-gapped environment](#air-gapped-environment).                                                     | The DS at the registrar points to it (the zone's root of trust). Only signs the DNSKEY set.                                      |
| **Active ZSK**              | Generated on the name server (if it is lost or compromised, the standby ZSK from the restic backup takes over), kept as an encrypted systemd credential. | Signs the zone every day.                                                                                                        |
| **Standby ZSK**             | Private key stored in encrypted backups, handled in RAM in an [air-gapped environment](#air-gapped-environment).                                         | Published in every keyset, so it can replace the active ZSK without a key session (without access to an air-gapped environment). |
| **Signed keysets** (`.skr`) | Nix repository. Public data.                                                                                                                             | The DNSKEY set signed by the KSK for consecutive 30-day windows (each valid 14 days beyond its window).                          |

The name server never sees the KSK. `nsd-dnssec` signs the zone with the ZSKs, publishes exactly the DNSKEY set of the bundle valid at that moment together with its KSK signatures, and validates the result from the KSKs before publishing it. The build checks every bundle against `ksk` and `key`. The signer logs a warning 60 days before the last bundle expires.

> [!WARNING]
> Once no bundle is valid `nsd-dnssec` fails, and the zone stops validating when the last published signature expires.

Algorithm used is ECDSAP256SHA256 (13), the algorithm with the widest validator support (see [Algorithm Rollover](#algorithm-rollover)).

`nsd-dnssec-ksk sign --key-id` (PKCS#11) is not used and needs further testing. Use it only with hardware that has no known key-extraction vulnerabilities (e.g. YubiKey firmware 5.7 or later, not affected by CVE-2024-45678).


## Operation


### Initial Setup

1. **On the name server**, generate the active ZSK with the command in
   `nsd.nix`. Put the credential and the printed public record (`zsk`) in
   the config.

2. **In an Air-Gapped Environment:**

   ```sh
   mkdir -m 700 /dev/shm/dnssec && cd /dev/shm/dnssec

   nsd-dnssec-ksk generate --zone "example.org"  # Generates `.pem`, `.dnskey` and prints DS.

   ldns-keygen -a ECDSAP256SHA256 "example.org"  # Generates standby ZSK.

   # Backup device is expected to be mounted at /mnt/backup-device.
   # Restic asks for the password. Don't put it in the environment.
   export RESTIC_REPOSITORY="/mnt/backup-device/dns/example.org/dnssec"

   # Initialize the repository (only first time).
   restic init

   restic backup /dev/shm/dnssec

   # Don't forget to unmount the backup device.
   umount /mnt/backup-device
   ```

3. **Keyset**, one DNSKEY record per line: the KSK (`*.dnskey`), the active
   ZSK (`zsk` from the config) and the standby ZSK (`K*.key` of *Step 2*).

   Sign 13 consecutive windows:

   ```sh
   nsd-dnssec-ksk sign --zone "example.org" \
                       --keyset keyset \
                       --start 2026-12-01 \
                       --windows 13 \
                       --key-pem "Kexample.org.+013+<tag>.pem" \
                       -o "example.org.skr"
   ```

   Pick `--start` on or before the day you deploy.

4. **Take out**: `example.org.skr`, the `keyset` file, the KSK's `.dnskey`
   file (its line goes into `ksk`), and the DS line. All these assets are
   public. Commit keyset next to the `.skr` for the next session.
   **Power Off.**


5. **Deploy**, then check `journalctl -u nsd-dnssec` and validate with the
   KSK as trust anchor before the registrar knows about it:

   ```sh
   drill -k "Kexample.org.+013+<tag>.dnskey" -S example.org @ns.example.org   # "Chase successful"
   ```

6. **Submit the DS** at the registrar (printed by `generate`, or
   `nsd-dnssec-ds example.org` on the server).

7. Copy encrypted backup following the 3-2-1 rule (the repository contents
   are encrypted, so it can be copied from an online machine).


### Yearly Session

Before the warning in the journal:

1. **In an Air-Gapped Environment:**

   Restore the KSK and the standby ZSK to `/dev/shm/dnssec`:

   ```sh
   export RESTIC_REPOSITORY="/mnt/backup-device/dns/example.org/dnssec"
   restic restore latest --target /
   umount /mnt/backup-device
   cd /dev/shm/dnssec
   ```

2. Sign with the keyset file from the repository (unless rolling a key, below),
   with `--start` on or before the day you will deploy, 13 consecutive windows.

3. **Power off.** Replace `example.org.skr` in the repository and deploy.
   - The build verifies the new file.
   - The signer switches to its bundles right away.


#### Optional ZSK Rollover

1. On the server, generate a new ZSK credential under a new name and add it
   to `key` next to the current one.

2. Sign windows 1-2 with a keyset containing both ZSKs, and windows 3-13
   with only the new one (two `sign` runs with consecutive `--start`
   dates, concatenated into one `.skr`).

3. While both are published, the signer signs with both; afterwards only
   with the new one. Remove the old credential once window 2 has ended.


## Algorithm Rollover

The conservative procedure of RFC 6781 (section 4.1.4), tested end to end
with this module (with Ed25519 standing in for the new algorithm). "TTL"
means the largest TTL in the zone; wait at least a day to also cover the
secondaries.

| Step         | Config / session                                                                                                                                                                                                               | Validates from |
| ------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | -------------- |
| 1. Pre-sign  | New-algorithm ZSK in `key` with `sign-unpublished = true`. Keysets unchanged.                                                                                                                                                  | old KSK        |
| 2. Publish   | Session A: generate the new KSK (backup as above); sign keysets containing both KSKs and both ZSKs with **both** KSKs (`--key-pem` twice), starting at least a TTL after step 1. `ksk` lists both; `sign-unpublished` removed. | both           |
| 3. DS swap   | At the registrar, replace the old DS with the new one (or add, then remove). Wait for the parent's DS TTL.                                                                                                                     | both           |
| 4. Unpublish | Session B, only after step 3: keysets with the new KSK and ZSK only, signed by the new KSK. `ksk` lists the new KSK; old ZSK in `key` with `sign-unpublished = true`.                                                          | new KSK        |
| 5. Clean up  | At least a TTL later: remove the old ZSK from `key`.                                                                                                                                                                           | new KSK        |

A planned KSK rollover with the same algorithm is the same without steps 1
and 5.

The build refuses keysets that publish an algorithm without a configured
ZSK, and keysets not signed by every listed KSK they contain.

**Before moving to a post-quantum algorithm** (ML-DSA is an IETF draft as
of December 2026), all of these need to hold:

- the algorithm has a standardised number and is validated by the major
  resolvers (a zone signed only with an unknown algorithm counts as
  unsigned);
- ldns (or a replacement signer in this module) can sign with it; the
  `nsd-dnssec-ksk` tool needs an `ALGORITHMS` entry (dnspython already has
  ML-DSA-44);
- the name servers handle the larger answers: ML-DSA-44 signatures are
  about 2.4 KB, so most signed answers will go over TCP.


## Emergencies


### Name server lost, or active ZSK lost or compromised.

> [!NOTE]
> No air-gapped environment and no registrar interaction needed.

Restore the standby ZSK from the backup, encrypt it as a credential on the (new) host, set `zsk` to its public record and deploy. At the
next key session, generate a new standby ZSK.


### Backup medium lost or stolen.

> [!NOTE]
> The KSK in it is protected by the restic password (symmetric encryption). Changing the password afterwards does not protect the stolen copy.

With a strong passphrase, make a new copy on a new medium and carry on. If the passphrase might be weak or known, roll the KSK.


### KSK compromised, or all copies lost.

Roll the KSK through the registrar:

1. Generate a new KSK as in the [Initial Setup](#initial-setup). Replace the
   old KSK with it in the keyset, and add it to `ksk` next to the old one.

2. Submit its DS alongside the old one (or instead of it if the old KSK is
   lost: validators that still have the old DS cached fail until its TTL
   has passed).

3. Wait for the DS TTL and sign new keysets with the new KSK.

4. Deploy, then remove the old DS, and after its TTL the old KSK from
   `ksk`.


## Known Risks and Limitations

- The server holds the signed keysets for the whole year. Someone who takes over the server gets the ZSK and those keysets, and can serve signed data until the last bundle expires. Replacing the ZSK does not stop that — KSK rollover (DS change at the registrar) does. More frequent sessions with fewer windows shorten that period.
- Taking over registrar account bypasses every operational pre-caution. Using 2FA and, where offered, a registry lock is a must.
- The KSK is exactly as safe as the restic passphrase: use a long, generated one.
- `cds` and `zonemd` are not available with an offline KSK.
