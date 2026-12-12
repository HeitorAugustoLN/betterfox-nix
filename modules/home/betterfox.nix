{
  flake.modules.homeManager.betterfox =
    { config, lib, ... }:
    let
      cfg = config.programs.firefox.betterfox;
      versions = builtins.attrNames (import ../../data/firefox);

      # The minor part of a Betterfox version is a Betterfox revision, not a Firefox minor version.
      # A Betterfox release usually also covers the Firefox versions since the previous release.
      # Its release notes list them, and Betterfox's install.py treats them as compatible.
      defaultVersion =
        let
          inherit (config.programs.firefox) package;
          majorOf = version: lib.toInt (lib.versions.major version);
          firefoxMajor = majorOf package.version;
          releases = lib.sort lib.versionOlder (lib.remove "main" versions);
          releasesAtOrAbove = builtins.filter (version: majorOf version >= firefoxMajor) releases;
          lowestMajor = majorOf (builtins.head releasesAtOrAbove);
        in
        if package == null || releasesAtOrAbove == [ ] then
          "main"
        else
          lib.last (builtins.filter (version: majorOf version == lowestMajor) releasesAtOrAbove);
    in
    {
      options.programs.firefox.betterfox = {
        enable = lib.mkEnableOption "betterfox support in profiles";

        version = lib.mkOption {
          type = lib.types.enum versions;
          default = defaultVersion;
          defaultText = lib.literalMD ''
            The newest Betterfox release for the major version of `programs.firefox.package`.
            If Betterfox skipped that major version, the next major version it released is used instead.
            If `programs.firefox.package` is newer than every release or is `null`, `"main"` is used.
          '';
          example = "142.0";
          description = "The version of betterfox user.js used.";
        };

        profiles = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.submodule (
              { config, ... }:
              let
                data = (import ../../data/firefox).${cfg.version};
                smoothfoxData = (import ../../data/smoothfox).${cfg.version};
              in
              {
                config.flatSettings = lib.optionalAttrs config.enable (
                  builtins.foldl' (x: y: lib.recursiveUpdate x y) { } (
                    lib.mapAttrsToList (name: _: config.settings.${name}.flatSettings) data
                  )
                  // builtins.foldl' (x: y: lib.recursiveUpdate x y) { } (
                    lib.mapAttrsToList (name: _: config.settings.smoothfox.${name}.flatSettings) smoothfoxData
                  )
                );

                imports = lib.mapAttrsToList (
                  name: _:
                  { config, ... }:
                  {
                    settings.${name}.enable = lib.mkDefault config.enableAllSections;
                  }
                ) data;

                options = {
                  enable = lib.mkEnableOption "betterfox for this profile" // {
                    default = builtins.any (x: x.enable) (builtins.attrValues config.settings);
                    defaultText = "`true` when `settings` has any section enabled.";
                  };

                  enableAllSections = lib.mkEnableOption "all sections by default";

                  flatSettings = lib.mkOption {
                    type = lib.types.attrsOf lib.types.anything;
                    description = "All preferences.";
                    readOnly = true;
                  };

                  settings =
                    let
                      sectionOption = import ./_lib/section-option.nix { inherit lib; };
                    in
                    builtins.mapAttrs sectionOption data
                    // {
                      smoothfox = builtins.mapAttrs sectionOption smoothfoxData;
                    };
                };
              }
            )
          );

          default = { };
          description = "Configurations for each profile";
        };
      };

      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = builtins.all (
              profile:
              let
                smoothfoxEnabledSections = builtins.filter (section: profile.settings.smoothfox.${section}.enable) (
                  builtins.attrNames profile.settings.smoothfox
                );
              in
              builtins.length smoothfoxEnabledSections <= 1
            ) (builtins.attrValues cfg.profiles);
            message = "Only one smoothfox section can be enabled at a time across all profiles.";
          }
        ];

        programs.firefox.profiles = builtins.mapAttrs (_name: profile: {
          settings = profile.flatSettings;
        }) cfg.profiles;
      };
    };
}
