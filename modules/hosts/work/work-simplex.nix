## work-simplex: SimpleX Chat MCP server for Open WebUI.
## Runs the official @simplex-chat/mcp package (Streamable HTTP on 127.0.0.1:5226/mcp, Bearer token).
## The agent gets its own SimpleX profile; it can't see your existing chats.
##
## First start: `journalctl -u simplex-mcp -f` prints a one-time link/QR. Open it in your SimpleX
## app; whoever joins first becomes the owner and gets the control chat, where sends and connects
## are approved (/approve N, /approve #9 all, /pending, /list).
## Bearer token for Open WebUI: `sudo cat /var/lib/simplex-mcp/openwebui/headers.json`
## Open WebUI: Admin Panel > Settings > External Tools > + > MCP (Streamable HTTP),
##   URL http://127.0.0.1:5226/mcp, auth Bearer <token>.
{
  flake.nixosModules.work-simplex =
    { pkgs, lib, ... }:
    let
      version = "0.3.1";
      agent = "openwebui";
      displayName = "Open WebUI Agent";
      port = 5226;
      stateDir = "/var/lib/simplex-mcp";

      # Official Node build. nixpkgs' node links the shared libsqlite3.so, which shadows the
      # SQLCipher library bundled with the SimpleX core (same soname) and segfaults in
      # sqlite3_create_function_v2. The official build bundles SQLite statically, as SimpleX expects.
      nodeOfficial = pkgs.stdenv.mkDerivation rec {
        pname = "nodejs-official";
        version = "22.23.5";
        src = pkgs.fetchurl {
          url = "https://nodejs.org/dist/v${version}/node-v${version}-linux-x64.tar.xz";
          hash = "sha256-zeuGcKDIH1G03ErGGRn5sa2RezBL+CIeuTlXBmPSQPg=";
        };
        nativeBuildInputs = [ pkgs.autoPatchelfHook ];
        buildInputs = [ pkgs.stdenv.cc.cc.lib ];
        dontConfigure = true;
        dontBuild = true;
        installPhase = ''
          mkdir -p $out/bin
          cp bin/node $out/bin/node
        '';
      };
    in
    {
      users.users.simplex-mcp = {
        isSystemUser = true;
        group = "simplex-mcp";
        home = stateDir;
      };
      users.groups.simplex-mcp = { };

      # Not StateDirectory=: this systemd mounts it noexec (idmapped), and the package downloads
      # native code (SimpleX core + Node add-on) into it. Z re-owns anything systemd left behind.
      systemd.tmpfiles.rules = [
        "d ${stateDir} 0700 simplex-mcp simplex-mcp -"
        "Z ${stateDir} - simplex-mcp simplex-mcp -"
      ];

      systemd.services.simplex-mcp = {
        description = "SimpleX Chat MCP server (for Open WebUI)";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        before = [ "open-webui.service" ];
        wantedBy = [ "multi-user.target" ];
        path = [
          pkgs.nodejs_22
          pkgs.bash
          pkgs.coreutils
        ];
        environment = {
          # npm cache and the downloaded SimpleX core library (~/.cache/simplex-chat) live here.
          HOME = stateDir;
          # The prebuilt SimpleX core library needs these; NixOS has no global /usr/lib.
          LD_LIBRARY_PATH = lib.makeLibraryPath [
            pkgs.openssl
            pkgs.gmp
            pkgs.zlib
          ];
        };
        serviceConfig = {
          User = "simplex-mcp";
          Group = "simplex-mcp";
          WorkingDirectory = stateDir;
          PrivateTmp = true;
          ProtectHome = true;
          NoNewPrivileges = true;
          # --approve requests (default): sends/connects are approved by you in the SimpleX
          # control chat. Don't use `--approve host`: Open WebUI doesn't prompt for MCP calls.
          # Install the pinned package, then run its entry point with node directly: the npx/.bin
          # shim fails with "Permission denied" (exit 126) because cli.js isn't executable.
          ExecStartPre = lib.escapeShellArgs [
            "${pkgs.nodejs_22}/bin/npm"
            "install"
            "--prefix"
            "${stateDir}/pkg"
            "--no-fund"
            "--no-audit"
            "@simplex-chat/mcp@${version}"
          ];
          ExecStart = lib.escapeShellArgs [
            "${nodeOfficial}/bin/node"
            "${stateDir}/pkg/node_modules/@simplex-chat/mcp/dist/cli.js"
            "serve"
            agent
            "--data"
            "${stateDir}/${agent}"
            "--port"
            (toString port)
            "--display-name"
            displayName
          ];
          Restart = "on-failure";
          RestartSec = 10;
        };
      };
    };
}
