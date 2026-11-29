{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    flake-compat = {
      url = "github:edolstra/flake-compat";
      flake = false;
    };
    devshell = {
      url = "github:numtide/devshell";
      inputs = {
        nixpkgs.follows = "nixpkgs";
      };
    };
  };

  outputs = {
    self,
    nixpkgs,
    flake-utils,
    devshell,
    ...
  } @inputs:
    flake-utils.lib.eachDefaultSystem (system: let
      pkgs = import nixpkgs {
        inherit system;
        overlays = [ devshell.overlays.default ];
      };
      version = "0.1.0";
    in rec {
      packages.default = pkgs.buildGoModule {
        pname = "dolly";
        inherit version;
        src = ./.;
        env.CGO_ENABLED = 0;
        vendorHash = "sha256-Wg7nkyLA2yjgolYmAEbOvw7UVEBrDfe8hMI8h8RvDG0=";
        # same version variables as .goreleaser.yaml, shown by `dolly --version`
        ldflags = [
          "-s" "-w"
          "-X github.com/prometheus/common/version.Revision=${self.rev or self.dirtyRev or "unknown"}"
          "-X github.com/prometheus/common/version.Version=v${version}"
          "-X github.com/prometheus/common/version.BuildDate=${self.lastModifiedDate}"
        ];
        meta.mainProgram = "dolly";
      };

      checks = {
        build = packages.default;
        lint = packages.default.overrideAttrs (old: {
          nativeBuildInputs = (old.nativeBuildInputs or []) ++ [pkgs.go-tools];
          doCheck = false;
          buildPhase = ''
            runHook preBuild
            export HOME="$TMPDIR"
            go vet ./...
            staticcheck ./...
            runHook postBuild
          '';
          installPhase = "touch $out";
        });
        fmt = pkgs.runCommand "gofumpt-check" {nativeBuildInputs = [pkgs.gofumpt];} ''
          unformatted="$(gofumpt -l ${./.})"
          if [ -n "$unformatted" ]; then
            echo "gofumpt: needs formatting:" >&2
            echo "$unformatted" >&2
            exit 1
          fi
          touch $out
        '';
      };

      formatter = pkgs.writeShellScriptBin "dolly-fmt" ''
        exec ${pkgs.gofumpt}/bin/gofumpt -w "''${@:-.}"
      '';

      devShells.default = pkgs.devshell.mkShell {
        name = "dolly";
        packages = with pkgs; [
          go
          gofumpt
          go-tools
          git
          nix
          goreleaser
        ];
        commands = [
          {
            name = "dolly-build";
            help = "build the dolly binary";
            command = ''go build -o dolly -ldflags "-w -s" .'';
          }
          {
            name = "dolly-lint";
            help = "run go vet, staticcheck and a gofumpt format check";
            command = ''
              go vet ./... && staticcheck ./...
              unformatted="$(gofumpt -l .)"
              if [ -n "$unformatted" ]; then
                echo "gofumpt: needs formatting:" >&2
                echo "$unformatted" >&2
                exit 1
              fi
            '';
          }
          {
            name = "dolly-test";
            help = "run the tests";
            command = "go test ./... \"$@\"";
          }
          {
            name = "dolly-fmt";
            help = "format all go code with gofumpt";
            command = "gofumpt -w .";
          }
          {
            name = "dolly-check";
            help = "run lint, build and test in one go (pre-push)";
            command = "dolly-lint && dolly-build && dolly-test";
          }
          {
            name = "dolly-run";
            help = "build and run dolly (e.g. dolly-run serve --refresh.interval=30s)";
            command = "dolly-build && ./dolly \"$@\"";
          }
          {
            name = "dolly-snapshot";
            help = "build a local goreleaser snapshot release";
            command = "goreleaser release --snapshot --clean";
          }
          {
            name = "dolly-tidy";
            help = "run go mod tidy (afterwards refresh vendorHash in flake.nix)";
            command = ''
              go mod tidy
              echo "if go.mod/go.sum changed, set vendorHash to lib.fakeHash in flake.nix and rebuild to get the new one"
            '';
          }
        ];
      };
    });
}
