# TEMPORARY: vendored from https://github.com/NixOS/nixpkgs/pull/591418
# (head 69d06452ff35b771a7a9ba9e6eca4f70731f2021). Local changes:
#   - mainProgram: the PR says "jj-musubi" but the installed binary is `musubi`.
#   - postInstall: install shell completions (the PR installs none), the
#     same way nixpkgs' jujutsu does.
# Wired in via the overlay in nix/base.nix, which prefers nixpkgs' own
# jj-musubi when it exists. Once 591418 lands, the plan is to switch to the
# upstream package and delete this directory, even if that means dropping the
# completions or re-adding them (and mainProgram) by wrapping upstream. See
# the jj-musubi comment in nix/base.nix.
{
  fetchFromGitHub,
  git,
  installShellFiles,
  jujutsu,
  lean4,
  lib,
  nix-update-script,
  openssh,
  pkg-config,
  rustPlatform,
  stdenv,
  zstd,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "jj-musubi";
  version = "0.47.1";
  __structuredAttrs = true;

  src = fetchFromGitHub {
    owner = "bos";
    repo = "jj-musubi";
    tag = "v${finalAttrs.version}";
    hash = "sha256-hiQDJf6/08SDCNxs+vN7zC/EF+te/vf2Swi0HP7mfaY=";
  };

  cargoHash = "sha256-gliTi21j3XqIMc7udbnMnU1JNu7SU9DsepeePG3jBXI=";

  nativeBuildInputs = [
    installShellFiles
    pkg-config
  ];

  buildInputs = [
    zstd
  ];

  nativeCheckInputs = [
    git
    jujutsu
    lean4
    openssh
  ];

  checkFlags = [
    # The fake sudo script uses /bin/rm and other FHS paths unavailable in the sandbox,
    # so cleanup fails and leaves the installation marker behind.
    "--skip=login::process_tests::service_installation_tracks_success_and_keeps_services_separate"
  ];

  env = {
    ZSTD_SYS_USE_PKG_CONFIG = true;
  };

  # Dynamic (COMPLETE=<shell>) completions also complete hub and hive names;
  # the static `musubi completion` script only knows commands, flags and
  # paths, so it's used just for nushell, which has no dynamic mode.
  postInstall = lib.optionalString (stdenv.buildPlatform.canExecute stdenv.hostPlatform) ''
    installShellCompletion --cmd musubi \
      --bash <(COMPLETE=bash $out/bin/musubi) \
      --fish <(COMPLETE=fish $out/bin/musubi) \
      --nushell <($out/bin/musubi completion nushell) \
      --zsh <(COMPLETE=zsh $out/bin/musubi)
  '';

  postPatch = ''
    patchShebangs contrib/upgrade-from-source
  '';

  doCheck = false;
  preCheck = ''
    cd formal
    lake build oracle
  '';

  passthru.updateScript = nix-update-script { };

  meta = {
    description = "Keep jj repos in sync across your machines, live";
    homepage = "https://github.com/bos/jj-musubi";
    changelog = "https://github.com/bos/jj-musubi/blob/v${finalAttrs.src.rev}/CHANGELOG.md";
    license = lib.licenses.asl20;
    maintainers = with lib.maintainers; [ bbigras ];
    mainProgram = "musubi";
  };
})
