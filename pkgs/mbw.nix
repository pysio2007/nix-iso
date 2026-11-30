{
  lib,
  stdenv,
  fetchFromGitHub,
  installShellFiles,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "mbw";
  version = "2.0";

  src = fetchFromGitHub {
    owner = "raas";
    repo = "mbw";
    rev = "v${finalAttrs.version}";
    hash = "sha256-oPSuORQFC+OuxnyUr5WvpC9yuT7HAjyK+qHHupK6dFw=";
  };

  nativeBuildInputs = [ installShellFiles ];

  installPhase = ''
    runHook preInstall
    install -Dm755 mbw -t $out/bin
    installManPage mbw.1
    runHook postInstall
  '';

  meta = {
    description = "Memory bandwidth benchmark";
    homepage = "https://github.com/raas/mbw";
    license = lib.licenses.gpl3Only;
    mainProgram = "mbw";
    platforms = lib.platforms.linux;
  };
})
