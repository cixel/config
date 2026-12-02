{ config, lib, pkgs, ... }:

# Runs the jj-musubi daemon (https://github.com/bos/jj-musubi) at login,
# declaratively, in place of `musubi daemon install`.
#
# It reproduces what `musubi daemon install` writes (crates/musubi/src/login.rs
# upstream) closely enough that musubi treats it as its own installation:
#
#   - The same launchd label (io.github.bos.musubi) / systemd unit name
#     (musubi.service), so `musubi daemon start` can find it.
#   - The `login-service` marker in musubi's state directory. With it, musubi
#     considers the daemon "managed" and asks launchctl/systemctl to start it
#     (kickstart / systemctl start) instead of spawning a second, unsupervised
#     daemon of its own after a `musubi daemon stop`.
#   - Restart only on failure (KeepAlive.SuccessfulExit = false /
#     Restart=on-failure), so `musubi daemon stop`, which exits cleanly,
#     stays stopped.
#
# The service manager doesn't see your shell's PATH, so the daemon gets an
# explicit one with nix's git, ssh/ssh-keygen and jj, which it shells out to.
#
# `musubi daemon uninstall` still works for the moment, but the next
# activation puts the agent and marker back. To turn it off for good, set
# `services.musubi.enable = false`, which also removes the marker.

let
  cfg = config.services.musubi;
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;

  # musubi uses $XDG_STATE_HOME/musubi, which home-manager also defaults
  # to ~/.local/state.
  stateDir = "${config.xdg.stateHome}/musubi";
  marker = "${stateDir}/login-service";
  label = "io.github.bos.musubi";
  plistPath = "${config.home.homeDirectory}/Library/LaunchAgents/${label}.plist";
  unitPath = "${config.xdg.configHome}/systemd/user/musubi.service";

  # Distinguishes our marker from one `musubi daemon install` wrote, so
  # disabling the module only removes its own. musubi only checks that the
  # file exists, never what it contains.
  markerText =
    (if isDarwin then "a launchd agent, ${plistPath}" else "a systemd user unit, ${unitPath}")
    + " (managed by home-manager)\n";

  path = lib.concatStringsSep ":" (
    [ (lib.makeBinPath ([ cfg.package ] ++ cfg.extraPackages)) ]
    ++ lib.optionals isDarwin [ "/usr/bin" "/bin" "/usr/sbin" "/sbin" ]
    ++ lib.optionals isLinux [ "/run/current-system/sw/bin" ]
  );
in
{
  options.services.musubi = {
    enable = lib.mkEnableOption "the jj-musubi daemon, started at login";

    package = lib.mkPackageOption pkgs "jj-musubi" { };

    extraPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [
        config.programs.git.package
        config.programs.jujutsu.package
        pkgs.openssh
      ];
      defaultText = lib.literalExpression ''
        [ config.programs.git.package config.programs.jujutsu.package pkgs.openssh ]
      '';
      description = ''
        Packages whose bin/ directories go first on the daemon's PATH. It
        runs git, ssh, ssh-keygen and jj.
      '';
    };

    loginMarker = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether to write musubi's `login-service` marker, so `musubi daemon
        start`/`restart` go through launchctl/systemctl instead of spawning a
        daemon outside the service manager.
      '';
    };
  };

  config = lib.mkMerge [
    # Always present (not under mkIf) so that disabling the module cleans up
    # the marker it wrote; otherwise musubi would keep trying to kickstart an
    # agent that no longer exists. Runs before the agent/unit is (re)loaded,
    # since launchd won't spawn a job whose log directory is missing.
    {
      home.activation.musubiLoginMarker =
        lib.hm.dag.entryBetween [ "setupLaunchAgents" "reloadSystemd" ] [ "writeBoundary" ]
          (
            if cfg.enable && cfg.loginMarker then
              ''
                run mkdir -p -m 700 ${lib.escapeShellArg stateDir}
                if [[ ! -v DRY_RUN ]]; then
                  printf '%s' ${lib.escapeShellArg markerText} > ${lib.escapeShellArg marker}
                fi
              ''
            else if cfg.enable then
              ''
                run mkdir -p -m 700 ${lib.escapeShellArg stateDir}
              ''
            else
              ''
                if grep -qs 'managed by home-manager' ${lib.escapeShellArg marker}; then
                  run rm -f ${lib.escapeShellArg marker}
                fi
              ''
          );
    }

    (lib.mkIf cfg.enable {
      home.packages = [ cfg.package ];
    })

    # Each of these asserts it's on its own platform, so guard them.
    (lib.mkIf (cfg.enable && isDarwin) {
      launchd.agents.musubi = {
        enable = true;
        # musubi targets gui/<uid> whenever there's a GUI login, so the agent
        # must be bootstrapped there for `launchctl kickstart` to find it.
        # That's home-manager's default (`domain = "gui"` on master,
        # hardcoded gui/$UID on release-26.05, which lacks the option), so
        # don't set it: the Intel hosts on 26.05 would fail to evaluate.
        config = {
          Label = label;
          ProgramArguments = [ (lib.getExe cfg.package) "daemon" ];
          EnvironmentVariables.PATH = path;
          RunAtLoad = true;
          KeepAlive.SuccessfulExit = false;
          LimitLoadToSessionType = [ "Aqua" "Background" ];
          ProcessType = "Background";
          StandardOutPath = "${stateDir}/daemon.log";
          StandardErrorPath = "${stateDir}/daemon.log";
        };
      };
    })

    (lib.mkIf (cfg.enable && isLinux) {
      systemd.user.services.musubi = {
        Unit.Description = "musubi: keeps jj repositories in sync across machines";
        Service = {
          ExecStart = "${lib.getExe cfg.package} daemon";
          Environment = [
            "PATH=${path}"
            # A user's systemd rarely has an ssh agent; musubi commands keep
            # this link pointed at a live one (same as upstream's unit).
            "SSH_AUTH_SOCK=${stateDir}/ssh-agent"
          ];
          Restart = "on-failure";
          RestartSec = 5;
        };
        Install.WantedBy = [ "default.target" ];
      };
    })
  ];
}
