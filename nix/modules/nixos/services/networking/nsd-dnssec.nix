{
  config,
  pkgs,
  lib,
  ...
}: let
  cfg = config.services.nsd-dnssec;
  nsd = config.services.nsd;
in let
  inherit (lib.lists) all concatMap elemAt filter findFirstIndex head optional unique;
  inherit (lib.meta) getExe getExe';
  inherit (lib.strings) concatLines concatMapStringsSep escapeShellArgs hasPrefix hasInfix literalExpression removeSuffix splitString substring;

  stateDir = "/var/lib/nsd-dnssec";
in {
  options = let
    inherit (lib.options) mkEnableOption mkOption mkPackageOption;
    inherit (lib.types) addCheck attrsOf bool enum int listOf nullOr path str submodule;
  in {
    services = {
      nsd-dnssec = let
        credRefType =
          addCheck (attrsOf str) (v:
            (v ? cred != v ? file)
            && all (n: builtins.elem n ["cred" "file"]) (builtins.attrNames v)
            && (v ? file -> (hasPrefix "/" v.file && !hasPrefix builtins.storeDir v.file)))
          // {description = "credential reference ({ cred = <credential>; } or { file = <absolute path outside the store>; })";};

        algorithmType = enum ["ECDSAP256SHA256" "ECDSAP384SHA384" "ED25519" "ED448"];

        # Options that can be set globally and overridden per zone.
        zoneDefaults = nullable: let
          t = type:
            if nullable
            then nullOr type
            else type;
          d = default:
            if nullable
            then null
            else default;
        in {
          algorithm = mkOption {
            type = t algorithmType;
            default = d "ECDSAP256SHA256";
            description = ''
              Algorithm of generated keys. Algorithm 13 (ECDSAP256SHA256) has the
              widest validator support. Only used when a key is generated;
              changing it later needs an algorithm rollover.
            '';
          };
          signature-validity = mkOption {
            type = t int;
            default = d 21;
            description = ''
              Signature lifetime in days. Keep it longer than the SOA expire value,
              so secondaries never serve expired signatures before they drop the
              zone.
            '';
          };
          nsec3 = mkOption {
            type = t bool;
            default = d false;
            description = ''
              Use NSEC3 (no extra iterations, no salt, RFC 9276) instead of NSEC.
              NSEC is simpler and enables aggressive negative caching; NSEC3 only
              makes listing all names in the zone harder.
            '';
          };
          zonemd = mkOption {
            type = t bool;
            default = d false;
            description = "Add a signed ZONEMD record (RFC 8976).";
          };
          cds = mkOption {
            type = t bool;
            default = d false;
            description = ''
              Publish CDS/CDNSKEY (RFC 7344, RFC 8078) for all keys, so a parent
              that supports it can install and update the DS by itself.
            '';
          };
          keys-dir = mkOption {
            type = t str;
            default = d "${stateDir}/keys/%s";
            description = ''
              Directory with a zone's `K<zone>.+<alg>+<id>.{key,private}` files;
              `%s` is replaced with the zone name. Every key in it is used, which
              is how a rollover is done: add the new key, then remove the old one
              once the parent's DS has changed. Not used for zones with `key`.
              BACK THESE UP: losing the key while the parent still has its DS
              makes the zone fail to resolve on validating resolvers.
            '';
          };
          generate-keys = mkOption {
            type = t bool;
            default = d true;
            description = "Generate a combined signing key (CSK) when keys-dir has none.";
          };
        };
      in {
        enable = mkEnableOption "DNSSEC signing of zones served by NSD";

        package = mkPackageOption pkgs ["ldns" "examples"] {};

        settings = mkOption {
          default = {};
          example = literalExpression ''
            {
              zone = [
                (pkgs.custom.writeAuthZone "ueuie.earth" { /* ... */ })
                {
                  name = "example.org";
                  zonefile = ./example.org.zone;
                  nsec3 = true;
                  key = [{
                    private.cred = "dnssec-example.org";
                    public = "example.org. IN DNSKEY 257 3 13 ...";
                  }];
                }
              ];
            }
          '';
          description = ''
            Zones to sign. NSD serves signed zones but does not sign them; this
            service signs each zone with ldns, re-signs it on a timer and reloads
            NSD when it is enabled.

            Signed zones are written to `<zonesdir>/<name>.zone`, with `<name>`
            exactly as given. NSD's `%s` in zonefile expands to the zone name as
            written in its own config, so spell names the same in both (e.g.
            without trailing dot) and point NSD at the output with
            `zonefile = "''${config.services.nsd-dnssec.settings.zonesdir}/%s.zone"`.
          '';
          type = submodule {
            options =
              zoneDefaults false
              // {
                zonesdir = mkOption {
                  type = str;
                  default = "${stateDir}/zones";
                  description = "Directory the signed zones are written to.";
                };

                resign-interval = mkOption {
                  type = str;
                  default = "daily";
                  description = "systemd OnCalendar expression for re-signing all zones.";
                };

                zone = mkOption {
                  default = [];
                  description = "Zones to sign. Unset per-zone options use the value above.";
                  type = listOf (submodule {
                    options =
                      zoneDefaults true
                      // {
                        name = mkOption {
                          type = str;
                          description = "Zone name, also the signed file's name.";
                        };
                        zonefile = mkOption {
                          type = str;
                          description = "Unsigned zone file, e.g. generated into the store.";
                        };
                        ksk = mkOption {
                          type = listOf (addCheck str (hasInfix "DNSKEY"));
                          default = [];
                          description = ''
                            Offline KSK: the zone's trusted key-signing keys as
                            DNSKEY records (flags 257), i.e. the keys the parent's
                            DS records point to. Required with signed-keysets.
                          '';
                        };
                        signed-keysets = mkOption {
                          type = nullOr path;
                          default = null;
                          description = ''
                            Offline KSK: the file written by `nsd-dnssec-ksk sign`
                            in a key session. The KSK never comes to this host;
                            the zone is signed with the ZSKs from `key`, and the
                            DNSKEY set plus its KSK signature are taken from the
                            bundle valid at signing time. Checked at build time
                            against `ksk` and `key`. The signer logs a warning
                            60 days before the last bundle expires and fails once
                            none is valid.
                          '';
                        };
                        key = mkOption {
                          default = [];
                          description = ''
                            Keys given as credentials instead of keys-dir. The
                            private key (an ldns/BIND `.private` file) is secret
                            and comes from a credential; the public DNSKEY record
                            (the `.key` file's line) is not and is set here.
                            With signed-keysets these are the ZSKs (flags 256).
                          '';
                          type = listOf (submodule {
                            options = {
                              private = mkOption {
                                type = credRefType;
                                description = ''
                                  `{ cred = "name"; }` expects the credential on
                                  systemd.services.nsd-dnssec (e.g. via
                                  SetCredentialEncrypted); `{ file = "/path"; }`
                                  loads it with LoadCredential.
                                '';
                              };
                              public = mkOption {
                                type = addCheck str (hasInfix "DNSKEY");
                                description = "The key's DNSKEY record, as in its `.key` file.";
                              };
                              sign-unpublished = mkOption {
                                type = bool;
                                default = false;
                                description = ''
                                  Offline KSK only: sign with this ZSK even while
                                  the current signed keyset does not publish it.
                                  Used for the first and last step of an
                                  algorithm rollover (RFC 6781, section 4.1.4).
                                '';
                              };
                            };
                          });
                        };
                      };
                  });
                };
              };
          };
        };
      };
    };
  };

  config = let
    inherit (lib.modules) mkIf mkMerge;
  in
    mkIf cfg.enable (let
      normalizeZone = removeSuffix ".";

      credName = ref: ref.cred or "nsd-dnssec-${substring 0 12 (builtins.hashString "sha256" ref.file)}";

      offline = z: z.signed-keysets != null;

      # Per-zone value, falling back to the global default in settings.
      get = z: n:
        if z.${n} != null
        then z.${n}
        else cfg.settings.${n};

      flag = b:
        if b
        then "1"
        else "0";

      group =
        if nsd.enable
        then nsd.group or "nsd"
        else "nsd-dnssec";
    in let
      systemctl = getExe' config.systemd.package "systemctl";
      checkzone = getExe' pkgs.nsd "nsd-checkzone";
    in
      mkMerge [
        {
          assertions =
            [
              {
                assertion = cfg.settings.zone != [];
                message = "services.nsd-dnssec: settings.zone is empty.";
              }
              {
                assertion = let names = map (z: normalizeZone z.name) cfg.settings.zone; in unique names == names;
                message = "services.nsd-dnssec: a zone is listed more than once in settings.zone.";
              }
              {
                assertion = !nsd.enable || (nsd.settings.server.chroot or "") == "";
                message = "services.nsd-dnssec: signed zones are written outside NSD's chroot; leave services.nsd.settings.server.chroot empty.";
              }
            ]
            ++ map (z: {
              assertion = hasPrefix "/" z.zonefile;
              message = "services.nsd-dnssec: zone ${z.name} needs an absolute zonefile.";
            })
            cfg.settings.zone
            ++ concatMap (z: let
              # ────────────────────────────────────────────────────────────────────────
              # NOTE: Field after DNSKEY in a record, i.e. its flags (256 ZSK, 257 KSK).
              # ────────────────────────────────────────────────────────────────────────
              dnskeyFlags = record: let
                words = filter (w: builtins.isString w && w != "") (builtins.split "[[:space:]]+" record);
                i = findFirstIndex (w: w == "DNSKEY") null words;
              in
                if i == null
                then null
                else elemAt words (i + 1);

              prefix = "services.nsd-dnssec: zone ${z.name} uses signed-keysets";
            in [
              {
                assertion = z.ksk != [] && all (k: dnskeyFlags k == "257") z.ksk;
                message = "${prefix} and needs its KSK DNSKEY records (flags 257) in ksk.";
              }
              {
                assertion = z.key != [] && all (k: dnskeyFlags k.public == "256") z.key;
                message = "${prefix} and needs its ZSKs (flags 256) as credentials in key.";
              }
              {
                assertion = !(get z "cds") && !(get z "zonemd");
                message = "${prefix}; cds and zonemd are not supported with an offline KSK (CDS must be signed by the KSK, ZONEMD would cover the replaced signature).";
              }
            ]) (filter offline cfg.settings.zone)
            ++ map (z: {
              assertion = offline z || !(lib.any (k: k.sign-unpublished) z.key);
              message = "services.nsd-dnssec: zone ${z.name} sets sign-unpublished, which only applies with signed-keysets.";
            })
            cfg.settings.zone
            ++ map (z: {
              assertion = get z "signature-validity" >= 7;
              message = "services.nsd-dnssec: signature-validity of ${z.name} should be at least 7 days, so a few failed re-sign runs do not take the zone down.";
            })
            cfg.settings.zone;
        }
        {
          # Separate user so the internet-facing daemon cannot read the keys; the
          # shared group lets NSD read the signed zones.
          users = {
            groups = {
              nsd-dnssec = mkIf (!nsd.enable) {};
            };

            users = {
              nsd-dnssec = {
                inherit group;
                description = "NSD DNSSEC signer";
                isSystemUser = true;
              };
            };
          };

          # Initial and on-rebuild signing. RemainAfterExit makes a rebuild that
          # changes a zone restart (re-sign) it, and NSD waits for it on boot.
          systemd = {
            services = {
              nsd-dnssec = {
                description = "Sign zones with DNSSEC";
                wantedBy = ["multi-user.target"] ++ optional nsd.enable "nsd.service";
                before = optional nsd.enable "nsd.service";

                serviceConfig = {
                  Type = "oneshot";
                  RemainAfterExit = true;
                  ExecStart = let
                    signer = let
                      trustAnchors = z: pkgs.writeText "${normalizeZone z.name}-ksk" (concatLines z.ksk);

                      # Unsigned zones from the store are checked when the signer is built, and
                      # signed keysets against the configured KSKs and ZSKs.
                      checkedInputs = pkgs.runCommandLocal "nsd-dnssec-inputs" {} ''
                        ${concatMapStringsSep "\n" (z: "${checkzone} ${escapeShellArgs [(normalizeZone z.name) z.zonefile]}") (filter (z: hasPrefix builtins.storeDir z.zonefile) cfg.settings.zone)}
                        ${concatMapStringsSep "\n" (z:
                            "${getExe pkgs.nsd-dnssec-ksk} verify "
                            + escapeShellArgs (["--zone" (normalizeZone z.name)]
                              ++ concatMap (k: ["--ksk" k]) z.ksk
                              ++ concatMap (k: ["--zsk" k.public]) z.key
                              ++ ["${z.signed-keysets}"]))
                          (filter offline cfg.settings.zone)}
                        touch $out
                      '';
                    in
                      pkgs.writeShellApplication {
                        name = "nsd-dnssec-sign";
                        runtimeInputs = with pkgs; [nsd-dnssec-ksk coreutils gawk util-linux] ++ [cfg.package];
                        text = ''
                          # Inputs checked at build time: ${checkedInputs}
                          state=''${STATE_DIRECTORY:?run this through nsd-dnssec.service}
                          state=''${state%%:*}
                          zonesdir=${escapeShellArgs [cfg.settings.zonesdir]}
                          mkdir -p "$zonesdir"
                          exec 9>"$state/.lock"
                          flock 9

                          work=$(mktemp -d)
                          trap 'rm -rf "$work"' EXIT
                          shopt -s nullglob

                          serial_of() { ldns-read-zone "$1" | awk '$4 == "SOA" { print $7; exit }'; }

                          # usage: sign_zone <file name> <zone> <unsigned file> <keys dir> <algorithm>
                          #          <validity days> <nsec3> <zonemd> <cds> <generate>
                          #          <signed keysets or ""> <trusted KSKs or "">
                          #          [<credential> <public DNSKEY> <sign unpublished>]...
                          sign_zone() {
                            local name=$1 zone=$2 src=$3 keydir=$4 alg=$5 validity=$6 nsec3=$7 zonemd=$8 cds=$9 generate=''${10}
                            local skr=''${11} anchors=''${12}
                            shift 12
                            local out="$zonesdir/$name.zone" keys=() unpublished=() privs k i=0
                            local src_serial cur_serial=0 new_serial

                            if (( $# > 0 )); then
                              # Keys from credentials; the public DNSKEY comes from the config,
                              # since ldns would otherwise derive a ZSK (flags 256) from the
                              # private key alone.
                              while (( $# >= 3 )); do
                                k="''${CREDENTIALS_DIRECTORY:-/nonexistent}/$1"
                                if [[ ! -r $k ]]; then
                                  echo "<3>$zone: credential '$1' is not available to nsd-dnssec.service" >&2
                                  return 1
                                fi
                                (umask 077 && cp "$k" "$work/$zone.key$i.private")
                                printf '%s\n' "$2" > "$work/$zone.key$i.key"
                                keys+=("$work/$zone.key$i")
                                if [[ $3 == 1 ]]; then unpublished+=("$work/$zone.key$i"); fi
                                i=$((i + 1))
                                shift 3
                              done
                            else
                              keydir=''${keydir//%s/$zone}
                              privs=("$keydir/K$zone".+*.private)
                              if (( ''${#privs[@]} == 0 )); then
                                if [[ $generate != 1 ]]; then
                                  echo "<3>$zone: no keys in $keydir and generate-keys is off" >&2
                                  return 1
                                fi
                                (umask 077 && mkdir -p "$keydir" && cd "$keydir" && ldns-keygen -a "$alg" -k "$zone" >/dev/null)
                                privs=("$keydir/K$zone".+*.private)
                                echo "<5>$zone: generated a new key. Submit this DS to the parent only once the signed zone is served:"
                                for k in "''${privs[@]}"; do ldns-key2ds -n -2 "''${k%.private}.key"; done
                              fi
                              for k in "''${privs[@]}"; do keys+=("''${k%.private}"); done
                            fi

                            # Offline KSK: take the DNSKEY set and its KSK signatures from the
                            # keyset bundle valid now. Sign with the ZSKs it publishes, plus those
                            # marked sign-unpublished (algorithm rollover), and require a
                            # published ZSK for every algorithm in the DNSKEY set.
                            if [[ -n $skr ]]; then
                              local published usable=() covered="" rdata alg
                              nsd-dnssec-ksk current --zone "$zone" "$skr" > "$work/$zone.bundle"
                              published=$(ldns-read-zone "$work/$zone.bundle" | awk '$4 == "DNSKEY" { print $5, $6, $7, $8 }')
                              for k in "''${keys[@]}"; do
                                rdata=$(ldns-read-zone "$k.key" | awk '$4 == "DNSKEY" { print $5, $6, $7, $8 }')
                                if grep -qxF "$rdata" <<< "$published"; then
                                  usable+=("$k")
                                  covered+=" $(cut -d' ' -f3 <<< "$rdata")"
                                elif [[ " ''${unpublished[*]} " == *" $k "* ]]; then
                                  usable+=("$k")
                                fi
                              done
                              while read -r alg; do
                                if [[ " $covered " != *" $alg "* ]]; then
                                  echo "<3>$zone: the signed keyset publishes algorithm $alg, but no configured ZSK of it" >&2
                                  return 1
                                fi
                              done < <(cut -d' ' -f3 <<< "$published" | sort -u)
                              keys=("''${usable[@]}")
                            fi

                            # The configured file may rely on the zone name as implicit origin.
                            # shellcheck disable=SC2016
                            { printf '$ORIGIN %s.\n' "$zone"; cat "$src"; } > "$work/$zone.src"

                            # Serial never goes backwards: use the configured one when it is
                            # newer, otherwise bump the published one, since new signatures are
                            # a zone change that secondaries must transfer.
                            src_serial=$(serial_of "$work/$zone.src")
                            if [[ -s $out ]]; then cur_serial=$(serial_of "$out"); fi
                            if (( src_serial > cur_serial )); then
                              new_serial=$src_serial
                            else
                              new_serial=$(( (cur_serial + 1) % 4294967296 ))
                            fi
                            ldns-read-zone -S "$new_serial" "$work/$zone.src" > "$work/$zone.unsigned"

                            if [[ -n $skr ]]; then
                              awk '$4 == "DNSKEY"' "$work/$zone.bundle" >> "$work/$zone.unsigned"
                            fi

                            # RFC 7344/8078: let the parent pick up DS changes automatically.
                            if [[ $cds == 1 ]]; then
                              for k in "''${keys[@]}"; do
                                ldns-key2ds -n -2 "$k.key" | awk 'BEGIN { OFS = "\t" } { $4 = "CDS"; print }'
                                awk '{ for (i = 1; i <= NF; i++) if ($i == "DNSKEY") { printf "%s\t3600\tIN\tCDNSKEY\t%s %s %s %s\n", $1, $(i+1), $(i+2), $(i+3), $(i+4); exit } }' "$k.key"
                              done >> "$work/$zone.unsigned"
                            fi

                            local args=(-f "$work/$zone.signed" -o "$zone."
                              -i "$(date -u -d '1 hour ago' +%Y%m%d%H%M%S)"
                              -e "$(date -u -d "$validity days" +%Y%m%d%H%M%S)")
                            # RFC 9276: NSEC3 with zero extra iterations and no salt.
                            if [[ $nsec3 == 1 ]]; then args+=(-n -t 0); fi
                            if [[ $zonemd == 1 ]]; then args+=(-z simple:sha384); fi

                            ldns-signzone "''${args[@]}" "$work/$zone.unsigned" "''${keys[@]}"

                            if [[ -n $skr ]]; then
                              # Publish exactly the bundle's DNSKEY set with its KSK signatures:
                              # ldns adds the DNSKEYs of unpublished ZSKs and signs the set with
                              # the ZSKs. Then validate from the KSKs as trust anchors.
                              awk '$4 != "DNSKEY" && !($4 == "RRSIG" && $5 == "DNSKEY")' "$work/$zone.signed" > "$work/$zone.spliced"
                              cat "$work/$zone.bundle" >> "$work/$zone.spliced"
                              mv "$work/$zone.spliced" "$work/$zone.signed"
                              ldns-verify-zone -k "$anchors" "$work/$zone.signed" >/dev/null
                            else
                              ldns-verify-zone "$work/$zone.signed" >/dev/null
                            fi
                            ${checkzone} "$zone" "$work/$zone.signed" >/dev/null

                            cp "$work/$zone.signed" "$out.new"
                            mv -f "$out.new" "$out"
                            echo "<6>$zone: signed with ''${#keys[@]} key(s), serial $new_serial, signatures valid for $validity days"
                          }

                          ${concatLines (map (z:
                              "sign_zone "
                              + escapeShellArgs ([
                                  z.name
                                  (normalizeZone z.name)
                                  z.zonefile
                                  (get z "keys-dir")
                                  (get z "algorithm")
                                  (toString (get z "signature-validity"))
                                  (flag (get z "nsec3"))
                                  (flag (get z "zonemd"))
                                  (flag (get z "cds"))
                                  (flag (get z "generate-keys"))
                                  (
                                    if offline z
                                    then "${z.signed-keysets}"
                                    else ""
                                  )
                                  (
                                    if offline z
                                    then "${trustAnchors z}"
                                    else ""
                                  )
                                ]
                                ++ concatMap (k: [(credName k.private) k.public (flag k.sign-unpublished)]) z.key))
                            cfg.settings.zone)}
                        '';
                      };
                  in
                    getExe signer;
                  # "+": runs outside the sandbox, as root. --no-block avoids waiting
                  # on an NSD start job that is itself waiting for this unit.
                  ExecStartPost = let
                    reload-nsd = "+${systemctl} --no-block try-reload-or-restart nsd.service";
                  in
                    optional nsd.enable reload-nsd;

                  User = "nsd-dnssec";
                  Group = group;
                  StateDirectory = "nsd-dnssec";
                  StateDirectoryMode = "0750";
                  UMask = "0027";

                  ReadWritePaths = let
                    # Directories outside the state directory need to be writable explicitly;
                    # "-" keeps the unit working when one does not exist (yet).
                    outsideState = p: !(hasPrefix "${stateDir}/" p);
                    keyDirPrefix = z: head (splitString "%s" (get z "keys-dir"));
                  in
                    unique (map (p: "-${p}") (filter outsideState ([cfg.settings.zonesdir] ++ map keyDirPrefix cfg.settings.zone)));
                  LoadCredential = let
                    keyRefs = concatMap (z: map (k: k.private) z.key) cfg.settings.zone;
                  in
                    unique (map (r: "${credName r}:${r.file}") (filter (r: r ? file) keyRefs));

                  # Signing needs no network and no privileges.
                  PrivateNetwork = true;
                  RestrictAddressFamilies = ["AF_UNIX"];
                  CapabilityBoundingSet = "";
                  NoNewPrivileges = true;
                  ProtectSystem = "strict";
                  ProtectHome = true;
                  PrivateTmp = true;
                  PrivateDevices = true;
                  ProtectKernelTunables = true;
                  ProtectKernelModules = true;
                  ProtectKernelLogs = true;
                  ProtectControlGroups = true;
                  ProtectClock = true;
                  ProtectHostname = true;
                  RestrictNamespaces = true;
                  RestrictRealtime = true;
                  RestrictSUIDSGID = true;
                  LockPersonality = true;
                  MemoryDenyWriteExecute = true;
                  SystemCallArchitectures = "native";
                  SystemCallFilter = ["@system-service" "~@privileged @resources"];
                };
              };
            };
          };

          environment = {
            systemPackages = let
              # Prints the DS (and the DNSKEY it derives from) of every key-signing key
              # published in a signed zone, for submission at the registrar.
              dsHelper = pkgs.writeShellApplication {
                name = "nsd-dnssec-ds";
                runtimeInputs = with pkgs; [coreutils gawk] ++ [cfg.package];
                text = ''
                  name=''${1:?usage: nsd-dnssec-ds <zone name as in settings.zone>}
                  tmp=$(mktemp -d)
                  trap 'rm -rf "$tmp"' EXIT
                  ldns-read-zone -E DNSKEY ${escapeShellArgs [cfg.settings.zonesdir]}/"$name.zone" | awk '$5 == 257' | while IFS= read -r rr; do
                    printf '%s\n' "$rr" > "$tmp/key"
                    printf '%s\n' "$rr"
                    ldns-key2ds -n -2 "$tmp/key"
                  done
                '';
              };
            in [dsHelper];
          };
        }
        {
          # ────────────────────────────────────────────────────────────────────────
          # NOTE: Periodic re-signing restarts the unit above, so its credentials
          #       and sandbox apply.
          # ────────────────────────────────────────────────────────────────────────
          systemd = {
            services = {
              nsd-dnssec-resign = {
                description = "Re-sign zones with DNSSEC";
                serviceConfig = {
                  Type = "oneshot";
                  ExecStart = "${systemctl} restart nsd-dnssec.service";
                };
              };
            };

            timers = {
              nsd-dnssec-resign = {
                description = "Re-sign zones with DNSSEC";
                wantedBy = ["timers.target"];
                timerConfig = {
                  OnCalendar = cfg.settings.resign-interval;
                  Persistent = true;
                  RandomizedDelaySec = "1h";
                };
              };
            };
          };
        }
      ]);

  meta = {
    doc = ./nsd-dnssec.md;
    maintainers = with lib.maintainers; [alexandrutocar];
  };
}
