{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "intel-mlc";
  version = "3.13";

  src = fetchurl {
    url = "https://downloadmirror.intel.com/926327/mlc_v${finalAttrs.version}.tgz";
    hash = "sha256-qFN+j/P61ibXWjg/q8IkzMTMmKARHJmJ9/smtjnxIBk=";
  };
  sourceRoot = ".";

  nativeBuildInputs = [ autoPatchelfHook ];

  installPhase = ''
    runHook preInstall
    install -Dm755 Linux/mlc -t $out/bin
    install -Dm644 "Intel Memory Latency Tools Outbound License Agreement.pdf" -t $out/share/doc/intel-mlc
    install -Dm644 Documentation/readme_mlc_v${finalAttrs.version}.rst -t $out/share/doc/intel-mlc
    runHook postInstall
  '';

  meta = {
    description = "Intel Memory Latency Checker: memory latency and bandwidth measurement";
    homepage = "https://www.intel.com/content/www/us/en/developer/articles/tool/intelr-memory-latency-checker.html";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "mlc";
    platforms = [ "x86_64-linux" ];
  };
})
