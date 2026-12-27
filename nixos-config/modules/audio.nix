{ pkgs, lib, ... }:
{
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    extraLadspaPackages = [ pkgs.rnnoise-plugin ];
	
	# Override PipeWire configuration to increase the buffer size
	extraConfig.pipewire."99-buffer-fix" = {
		"context.properties" = {
		"default.clock.min-quantum" = 512;
		};
	};

	# Avoid SIGBUS when a USB audio device is unplugged mid-read.
	# USB nodes use ALSA read/write instead of mmap, so a removed device
	# returns ENODEV instead of faulting on an invalidated mapping.
	wireplumber.extraConfig."51-usb-alsa-no-mmap" = {
		"monitor.alsa.rules" = [
			{
				matches = [
					{ "node.name" = "~alsa_input\\.usb-.*"; }
					{ "node.name" = "~alsa_output\\.usb-.*"; }
				];
				actions.update-props."api.alsa.disable-mmap" = true;
			}
		];
	};
    # jack.enable = true;
  };

  # The Elgato Wave:3 can re-enumerate on USB (e.g. when its mute button is
  # pressed). PipeWire then keeps a stale ALSA capture stream that reports
  # RUNNING while hw_ptr stays at 0, so the mic goes silent until the session
  # manager is restarted. Recover automatically on re-enumeration, but only
  # when the stream is actually stuck, so a healthy re-add is left untouched.
  systemd.services.wave3-audio-recover = {
    description = "Recover Elgato Wave:3 capture after USB re-enumeration";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "wave3-audio-recover" ''
        export PATH="${lib.makeBinPath [ pkgs.coreutils pkgs.gawk pkgs.util-linux pkgs.systemd ]}"
        sleep 4

        card=""
        for c in /proc/asound/card*/; do
          if [ "$(cat "''${c}id" 2>/dev/null)" = "Wave3" ]; then card="$c"; break; fi
        done
        [ -n "$card" ] || exit 0

        st="''${card}pcm0c/sub0/status"
        [ -r "$st" ] || exit 0

        state=$(awk -F': ' '/^state:/{print $2}' "$st")
        hw=$(awk -F': *' '/^hw_ptr/{print $2}' "$st")

        if [ "$state" = "RUNNING" ] && [ "$hw" = "0" ]; then
          uid="$(id -u mangoose)"
          runuser -u mangoose -- env \
            XDG_RUNTIME_DIR="/run/user/$uid" \
            DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
            systemctl --user restart wireplumber || true
        fi
      '';
    };
  };

  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="sound", KERNEL=="card*", ATTRS{idVendor}=="0fd9", ATTRS{idProduct}=="0070", TAG+="systemd", ENV{SYSTEMD_WANTS}+="wave3-audio-recover.service"

    # USB audio interfaces: do not autosuspend. The 2000 ms autosuspend delay
    # makes the capture stream stall after a couple of seconds of quiet.
    # Elgato Wave:3
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="0fd9", ATTR{idProduct}=="0070", ATTR{power/autosuspend}="-1", ATTR{power/autosuspend_delay_ms}="-1"
    # Dell Universal Dock D6000 (audio)
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="17e9", ATTR{idProduct}=="6006", ATTR{power/autosuspend}="-1", ATTR{power/autosuspend_delay_ms}="-1"
    # Logitech StreamCam
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="046d", ATTR{idProduct}=="0893", ATTR{power/autosuspend}="-1", ATTR{power/autosuspend_delay_ms}="-1"
    # Nothing Headphone (1)
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="be58", ATTR{idProduct}=="0334", ATTR{power/autosuspend}="-1", ATTR{power/autosuspend_delay_ms}="-1"
  '';
}
