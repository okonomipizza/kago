{
  mkShell,
  zig,
  zls,
  pkgs,
}:
  mkShell {
    name = "zig-dev";
    packages = [
      zig
      zls
    ];

    shellHook = ''
      echo "Development environment loaded!"
      echo ""
      echo "  Zig: $(zig version)"
      echo ""
      echo "Ready for development!!"
    '';
}
