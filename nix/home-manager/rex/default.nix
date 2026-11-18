{ config, lib, pkgs, ... }:
let
  # nix-darwin's set-environment rebuilds PATH from scratch, dropping the bin
  # dir Rex prepends. Prefer REX_BIN_DIR so the CLI matches the running server.
  rexCli = pkgs.writeShellScriptBin "rex" ''
    for dir in \
      "''${REX_BIN_DIR:-}" \
      "$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS" \
      "/Applications/Rex Beta.app/Contents/Helpers/Rex Server.rex/Contents/MacOS" \
      "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS"
    do
      if [ -n "$dir" ] && [ -x "$dir/rex" ]; then
        exec "$dir/rex" "$@"
      fi
    done
    echo "rex: Rex CLI not found (is Rex installed?)" >&2
    exit 127
  '';

  ghostty = config.programs.ghostty.settings;

  # Ghostty "Gruvbox Dark Hard" base colors (ghostty.nix only sets palette).
  base = {
    background = "#1d2021";
    foreground = "#ebdbb2";
    cursor-color = "#ebdbb2";
    cursor-text = "#1d2021";
    selection-background = "#665c54";
    selection-foreground = "#ebdbb2";
  };

  themeFile = pkgs.writeText "gruvbox-dark-hard.ghostty" (lib.concatStringsSep "\n" (
    map (p: "palette = ${p}") ghostty.palette
    ++ lib.mapAttrsToList (k: v: "${k} = ${v}") base
  ) + "\n");
in
lib.mkMerge [
{
  home.packages = lib.optionals pkgs.stdenv.hostPlatform.isDarwin [ rexCli ];

  xdg.configFile."rex/init.lua".source = ./init.lua;
  xdg.configFile."rex/themes/gruvbox-dark-hard.ghostty".source = themeFile;
}

# Warn if the installed Rex's skill stub differs from agents/skills/rex/SKILL.md.
(lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
  home.activation.rexSkillDrift = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    rexTmp=$(mktemp -d)
    if (cd "$rexTmp" && ${lib.getExe rexCli} --autostart=false skill setup --agent pi --project --session-naming) >/dev/null 2>&1; then
      if ! diff -q \
          <(grep -v '^<!--' "$rexTmp/.agents/skills/rex/SKILL.md") \
          <(grep -v '^<!--' ${../agents/skills/rex/SKILL.md}) >/dev/null; then
        warnEcho "Rex's agent skill stub differs from nix/home-manager/agents/skills/rex/SKILL.md. Compare with: cd \$(mktemp -d) && rex skill setup --agent pi --project --session-naming && cat .agents/skills/rex/SKILL.md"
      fi
    else
      verboseEcho "rex skill drift check skipped (Rex CLI unavailable)"
    fi
    rm -rf "$rexTmp"
  '';
})

(lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
  targets.darwin.defaults."com.superlogical.rex" = {
    "Workspace.terminalStartupCommand" =
      "${lib.getExe config.programs.fish.package} --login --interactive";

    # Match ghostty.nix: disable Rex's default contrast/P3/palette adjustments
    # so truecolor gruvbox renders as-is.
    "Workspace.terminalImproveTextContrast" = false;
    "Workspace.terminalUsesDisplayP3" = false;
    "Workspace.terminalUseThemePalette" = false;
    "Workspace.terminalPaddingColor" = "background";
    "Workspace.terminalFontName" = "Hack";
  };
})
]
