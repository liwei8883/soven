import { describe, expect, it } from "vitest";
import { parseHeaderLines, parseMcpJsonSnippet } from "./ConnectionsScreen";

describe("parseHeaderLines", () => {
  it("parses colon and equals headers and preserves empty edit placeholders", () => {
    expect(
      parseHeaderLines(
        "Authorization: Bearer tok-123\nX-Tenant = demo\nX-Api-Key:\n# comment\ninvalid",
      ),
    ).toEqual({
      Authorization: "Bearer tok-123",
      "X-Tenant": "demo",
      "X-Api-Key": "",
    });
  });
});

describe("parseMcpJsonSnippet", () => {
  it("parses standard mcpServers JSON for remote and stdio entries", () => {
    const entries = parseMcpJsonSnippet(
      JSON.stringify({
        mcpServers: {
          "my-server": {
            url: "https://mcp.example.com/mcp",
            headers: { Authorization: "Bearer abc" },
            risk: "sensitive",
          },
          local_fs: {
            command: "npx",
            args: ["-y", "@modelcontextprotocol/server-filesystem", "./workspace"],
            env: { DEBUG: "1" },
          },
        },
      }),
    );
    expect(entries).toHaveLength(2);
    expect(entries[0]).toEqual({
      name: "my-server",
      command: "",
      url: "https://mcp.example.com/mcp",
      envText: "",
      headersText: "Authorization: Bearer abc",
      risk: "sensitive",
    });
    expect(entries[1]).toEqual({
      name: "local_fs",
      command: "npx -y @modelcontextprotocol/server-filesystem ./workspace",
      url: "",
      envText: "DEBUG=1",
      headersText: "",
      risk: "moderate",
    });
  });
});
