{
  fetchFromForgejo,
  fetchPnpmDeps,
  brotli,
  gzip,
  fd,
  nodejs,
  pnpm_12,
  pnpmConfigHook,
  pnpmBuildHook,
  stdenv,
  zstd,
  site ? "https://ueuie.earth",
}: let
  # Pinned to a major version, due to regular breaking changes in the store format
  pnpm = pnpm_12;
in
  stdenv.mkDerivation (finalAttrs: {
    pname = "notes";
    version = "unstable-89a20add639167878246fd2aab700701b3b50a6c";

    src = fetchFromForgejo {
      domain = "forge.ueuie.earth";
      owner = "alex";
      repo = "web";
      rev = "89a20add639167878246fd2aab700701b3b50a6c";
      hash = "sha256-ppjWdDwgyzSYDgMIm1rqwZh9pOXT21ogU8c7kv0s994=";

      # ────────────────────────────────────────────────────────────────────────
      # NOTE: Requests to /archive are behind auth-wall.
      # ────────────────────────────────────────────────────────────────────────
      forceFetchGit = true;
    };

    env = {
      ASTRO_TELEMETRY_DISABLED = "1";
      SITE_URL = site;
    };

    nativeBuildInputs =
      [
        nodejs
        pnpmConfigHook
        pnpmBuildHook
        pnpm
      ]
      ++ [
        # Sidecar File Generation
        brotli
        gzip
        fd
        zstd
      ];

    pnpmWorkspaces = ["notes"];

    pnpmDeps = fetchPnpmDeps {
      inherit (finalAttrs) pname version pnpmWorkspaces src;
      inherit pnpm;
      fetcherVersion = 5;
      hash = "sha256-yqngslWn6Zqw/lSzxqGSZeML9Iap+JjA4TOnU0/EVTM=";
    };

    installPhase = let
      workspacePath = "./src/client/apps/notes";
    in ''
      runHook preInstall

      pushd ${workspacePath}/.build

      echo "Sidecar files generation started."

      TARGET_FILES=$(
        {
          fd --type f --exec file --mime-type {} + |
            grep -E "text/|javascript|json|xml|svg|font/(ttf|otf)" |
            cut -d: -f1
          fd --type f --extension ttf --extension otf
        } | sort -u
      )

      if [ -z "$TARGET_FILES" ]; then
        echo "Could not find any compressable text-assets."
      else
        echo "Generate Brotli..."
        echo "$TARGET_FILES" | xargs -P 0 -I {} brotli -q 11 -w 24 -f -k "{}" -o "{}.br"

        echo "Generate Gzip..."
        echo "$TARGET_FILES" | xargs -P 0 -I {} gzip -9 -k -f "{}"

        echo "Generate Zstd..."
        echo "$TARGET_FILES" | xargs -P 0 -I {} zstd --ultra -22 -k -f "{}" -o "{}.zst"
      fi

      echo "Sidecar files generation completed."

      mkdir -p $out
      cp -r . $out/

      popd

      runHook postInstall
    '';

    passthru.caddy = let
      importBlock = "notes_config";
      extraConfig = ''
        (${importBlock}) {
          root * ${finalAttrs.finalPackage}

          # Content Negotiation
          @index-md {
            header_regexp Accept text/markdown
            path /
          }

          @md {
            header_regexp Accept text/markdown

            # Notes
            path /en/notes /en/notes/*
            path /de/notizen /de/notizen/*
          }

          route @md {
            uri strip_suffix /
            rewrite * {path}.md
            header Content-Type "text/markdown; charset=utf-8"
            file_server { precompressed br gzip zstd }
          }

          route @index-md {
            rewrite * index.md
            header Content-Type "text/markdown; charset=utf-8"
            file_server { precompressed br gzip zstd }
          }

          # Hashed Assets
          header /_astro/* Cache-Control "public, max-age=31536000, immutable"

          # HTML Pages
          header ?Cache-Control "no-cache"

          # Icons
          @icons path /favicon.svg /img/icons/*
          header @icons Cache-Control "max-age=3600, must-revalidate"

          # Redirects
          @en path /en /en/
          redir @en /en/notes 301

          @de path /de /de/
          redir @de /de/notizen 301

          # Compression
          encode zstd gzip
          file_server { precompressed br gzip zstd }

          # Error Handling
          handle_errors {
            @404 { expression {http.error.status_code} == 404 }
            rewrite @404 /404.html
            file_server { precompressed br gzip zstd }
          }
        }
      '';
    in {
      inherit importBlock extraConfig;
    };
  })
