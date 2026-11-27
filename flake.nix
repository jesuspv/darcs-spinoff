# From https://ertt.ca/nix/shell-scripts/
{
  description = "git subtree split mimic for darcs, optionally pruning the parent's history";

  inputs.flake-utils.url = "github:numtide/flake-utils";
  inputs.nixpkgs.url     = "nixpkgs";

  outputs = { self, flake-utils, nixpkgs, ... }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        bin  = pkgs.writeScriptBin name (builtins.readFile ./${name});
        name = "darcs-spinoff";
        path = bin.overrideAttrs(old: {
            buildCommand = "${old.buildCommand}\n patchShebangs $out";
            });
        pkgs = nixpkgs.legacyPackages.${system};
      in {
        packages.default       = self.packages.${system}.${name};
        packages.darcs-spinoff = pkgs.symlinkJoin {
          name        = name;
          paths       = [ path pkgs.coreutils pkgs.darcs pkgs.diffutils pkgs.gnugrep pkgs.gnused pkgs.python3 ];
          buildInputs = [ pkgs.makeWrapper ];
          postBuild   = "wrapProgram $out/bin/${name} --prefix PATH : $out/bin";
        };
      }
    ) // {
      # system-independent, as nixpkgs.overlays expects
      overlays.default = final: prev: {
        darcs-spinoff = self.packages.${prev.stdenv.hostPlatform.system}.default;
      };
    };
}
