{ pkgs, ... }:
{
  programs.firefox.enable = true;
  programs.steam.enable = true;

  programs._1password.enable = true;
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ "mangoose" ];
  };

services.printing = {
  enable = true;
  drivers = [
    # Add driver packages here if needed, e.g.:
	pkgs.hplip
    # pkgs.gutenprint
    # pkgs.brlaser
    # pkgs.epson-escpr2
  ];
};
  # Root editor
  environment.variables.EDITOR = "nvim";
  environment.variables.VISUAL = "nvim";
  security.sudo.extraConfig = ''
    Defaults env_keep += "EDITOR VISUAL"
  '';
}
