# TEMPORARY: upstream's prebuilt x86_64-darwin release of jj-musubi, used
# only on Intel Macs. Those hosts are pinned to nixpkgs 26.05 (26.11 dropped
# x86_64-darwin), whose rustc 1.95 can't build musubi: it pins jj-lib/jj-cli
# exactly, and they need rustc 1.97.1. Every other platform builds from
# source with ./package.nix. Selected by the jj-musubi overlay in
# nix/base.nix; delete together with ./package.nix (see the comment there).
#
# Keep `version` in step with ./package.nix. The hash is the tarball's line
# in the release's SHA256SUMS, converted with
# `nix hash convert --hash-algo sha256 --to sri <hex>`.
#
# The binary links only macOS system frameworks and libraries (zstd is
# static) and targets macOS 10.12+, so it needs no patching.
{
  fetchurl,
  installShellFiles,
  lib,
  stdenvNoCC,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "jj-musubi";
  version = "0.47.1";

  src = fetchurl {
    url = "https://github.com/bos/jj-musubi/releases/download/v${finalAttrs.version}/jj-musubi-${finalAttrs.version}-x86_64-apple-darwin.tar.gz";
    hash = "sha256-w6sWYNumU13YjkIupiafOH0nzIlmuVtK5Dp6UMutVkc=";
  };

  nativeBuildInputs = [ installShellFiles ];

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 musubi $out/bin/musubi
    runHook postInstall
  '';

  # Same completions as ./package.nix.
  postInstall = lib.optionalString (stdenvNoCC.buildPlatform.canExecute stdenvNoCC.hostPlatform) ''
    installShellCompletion --cmd musubi \
      --bash <(COMPLETE=bash $out/bin/musubi) \
      --fish <(COMPLETE=fish $out/bin/musubi) \
      --nushell <($out/bin/musubi completion nushell) \
      --zsh <(COMPLETE=zsh $out/bin/musubi)
  '';

  meta = {
    description = "Keep jj repos in sync across your machines, live";
    homepage = "https://github.com/bos/jj-musubi";
    changelog = "https://github.com/bos/jj-musubi/blob/v${finalAttrs.version}/CHANGELOG.md";
    license = lib.licenses.asl20;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-darwin" ];
    mainProgram = "musubi";
  };
})
