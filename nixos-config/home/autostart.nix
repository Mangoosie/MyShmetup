{ ... }:
{
  # Launch Vesktop via the Nix wrapper, which exports CHROME_DEVEL_SANDBOX
  # (plus GIO/XDG variables). Invoking the unwrapped electron binary directly
  # makes Chromium's sandbox CHECK fail with SIGILL on startup.
  xdg.configFile."autostart/vesktop.desktop" = {
    force = true;
    text = ''
      [Desktop Entry]
      Type=Application
      Name=Vesktop
      Comment=Alternative Discord client with Vencord built-in
      Exec=/run/current-system/sw/bin/vesktop %U
      StartupNotify=false
      Terminal=false
      Icon=vesktop
    '';
  };
}
