{ pkgs ? import
    (fetchTarball {
      # nixup: pin=jpetrucciani/nix;
      name = "jpetrucciani-2027-01-02";
      url = "https://github.com/jpetrucciani/nix/archive/c96aef70cd1e1f4514329210b10fce7fb5d4f077.tar.gz";
      sha256 = "0wdq0m59ic6x5wjk52d7sdyyibsca5pph2nzfk9v6adxd3lkddcn";
    })
    { }

}:
let
  name = "back9";
  version = (builtins.fromTOML (builtins.readFile ./tektite.toml)).package.version;
  tektiteEnv = pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux (
    let
      cc = "${pkgs.pkgsStatic.stdenv.cc}/bin/${pkgs.pkgsStatic.stdenv.cc.targetPrefix}cc";
      key =
        if pkgs.stdenv.hostPlatform.isAarch64
        then "TEKTITE_CC_AARCH64_UNKNOWN_LINUX_MUSL"
        else "TEKTITE_CC_X86_64_UNKNOWN_LINUX_MUSL";
    in
    { ${key} = cc; }
  );

  pkg = pkgs.buildTektite {
    pname = name;
    inherit version;
    src = pkgs.hax.filterSrc { path = ./.; };
    bins = [
      "fore"
      "wedge"
      "hook"
      "chip"
      "slice"
      "fairway"
      "scramble"
      "back9-stub"
    ];
    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      for bin in fore wedge hook chip slice fairway scramble back9-stub; do
        "$out/bin/$bin" --version | grep -F "${version}"
        "$out/bin/$bin" --completions bash >/dev/null
      done
      runHook postInstallCheck
    '';
    meta = {
      mainProgram = "fore";
    };
  };

  jfmt = pkgs.jfmt {
    extraGlobalExcludes = [
      "target/**"
      "tla/**"
      "docs/node_modules/**"
      "docs/.vitepress/cache/**"
      "docs/.vitepress/dist/**"
      "docs/pnpm-lock.yaml"
    ];
  };

  envVars = {
    NIXUP = "0.0.16";
  } // tektiteEnv;
  tools = with pkgs; {
    cli = [
      everystate
      jfmt
      nixup
      nodejs_22
      pnpm
      python3
    ];
    tektite = [ tektite ] ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.pkgsStatic.stdenv.cc ];
    scripts = pkgs.lib.attrsets.attrValues scripts;
  };

  scripts = with pkgs; { };
  paths = pkgs.lib.flatten [ (builtins.attrValues tools) ];
  env = pkgs.buildEnv {
    inherit name paths;
    buildInputs = paths;
  };
in
(env.overrideAttrs (old: {
  inherit name;
  env = (old.env or { }) // envVars;
})) // {
  inherit pkg scripts;
  inherit (pkgs) tektite;
}
