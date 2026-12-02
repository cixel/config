{ self, system, user, ... }:
let
  darwin = builtins.match ".*darwin" system != null;
  hm = self.inputs.home-manager;
in
{
  imports = [
    (if darwin
     then hm.darwinModules.home-manager
     else hm.nixosModules.home-manager)
  ];

  home-manager.useGlobalPkgs = true;
  home-manager.useUserPackages = true;
  home-manager.verbose = true;
  home-manager.backupFileExtension = "bak";

  # jj-musubi daemon at login (launchd agent / systemd user unit); also
  # installs the `musubi` CLI. See home-manager/musubi.nix.
  home-manager.sharedModules = [
    ./home-manager/musubi.nix
    { services.musubi.enable = true; }
  ];
  home-manager.users.${user} = import ./home-manager/home.nix {
    inherit darwin;
  };
}
