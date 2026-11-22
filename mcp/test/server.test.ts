import { test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { mkdtemp } from "node:fs/promises";
import { tmpdir } from "node:os";
import { makeVault, vaultsFile } from "./helpers.ts";

const NAMES = ["add_item", "add_section", "create_checklist", "create_project", "create_topic", "delete_flow", "delete_item", "delete_section", "edit_topic", "find_topic", "get_checklist", "get_flow", "get_slack_task", "list_checklists", "list_flows", "list_projects", "list_slack_tags", "list_vaults", "move_item", "move_section", "overwrite_topic", "read_topic", "rename_checklist", "rename_item", "rename_section", "search_content", "set_checked", "upsert_flow", "upsert_slack_task"];

async function connect(vaultsPath: string, slackDb?: string): Promise<Client> {
  const client = new Client({ name: "test", version: "0" });
  await client.connect(new StdioClientTransport({
    command: "node",
    args: [join(import.meta.dirname, "..", "dist", "index.js")],
    env: { ...process.env, SEQUENCE_VAULTS_FILE: vaultsPath, ...(slackDb ? { SEQUENCE_SLACK_DB: slackDb } : {}) } as Record<string, string>,
  }));
  return client;
}

const text = (r: unknown) => ((r as { content: { text: string }[] }).content[0].text);

test("server lists exactly the expected tools", async () => {
  const v = await makeVault({}, { git: true });
  const client = await connect(await vaultsFile([v]));
  try {
    const { tools } = await client.listTools();
    assert.deepEqual(tools.map((t) => t.name).sort(), NAMES);
  } finally {
    await client.close();
  }
});

test("find, create, read and edit round trip", async () => {
  const v = await makeVault({ "qris/qris-settlement-flow.puml": "@startuml\n@enduml" }, { git: true });
  const client = await connect(await vaultsFile([v]));
  try {
    const found = await client.callTool({ name: "find_topic", arguments: { query: "settlement" } });
    assert.match(text(found), /qris-settlement-flow\.puml/);
    await client.callTool({ name: "create_topic", arguments: { project: "qris", name: "notes.md", content: "hello" } });
    assert.equal(text(await client.callTool({ name: "read_topic", arguments: { path: "qris/notes.md" } })), "hello");
    const edit = await client.callTool({ name: "edit_topic", arguments: { path: "qris/notes.md", old: "hello", new: "bye" } });
    assert.notEqual((edit as { isError?: boolean }).isError, true);
    assert.equal(await readFile(join(v.path, "qris/notes.md"), "utf8"), "bye");
  } finally {
    await client.close();
  }
});

test("a bad vaults file returns an error result and the server stays alive", async () => {
  const client = await connect("/nonexistent/vaults.json");
  try {
    const first = await client.callTool({ name: "list_vaults", arguments: {} });
    assert.equal((first as { isError?: boolean }).isError, true);
    const second = await client.callTool({ name: "find_topic", arguments: { query: "x" } });
    assert.equal((second as { isError?: boolean }).isError, true);
  } finally {
    await client.close();
  }
});

const SLACK = {
  tag: "todo",
  channel_id: "C07R08WFC81",
  message_ts: "1794536057.965929",
  permalink: "https://amartha.slack.com/archives/C07R08WFC81/p1794536057965929",
  channel_name: "agent-network-eng",
  snippet: "Store internal_account_number",
  replies: 0,
  last_reply: "1794536057.965929",
};

test("upsert_slack_task round trip: created then updated", async () => {
  const db = join(await mkdtemp(join(tmpdir(), "srv-db-")), "slack-tasks.db");
  const client = await connect(await vaultsFile([]), db);
  try {
    const first = JSON.parse(text(await client.callTool({ name: "upsert_slack_task", arguments: SLACK })));
    assert.equal(first.action, "created");
    const second = JSON.parse(text(await client.callTool({ name: "upsert_slack_task", arguments: { ...SLACK, replies: 2 } })));
    assert.equal(second.action, "updated");
    assert.equal(second.thread_ts, "1794536057.965929");
  } finally {
    await client.close();
  }
});

test("upsert_slack_task with bad input returns an error and the server stays alive", async () => {
  const db = join(await mkdtemp(join(tmpdir(), "srv-db-")), "slack-tasks.db");
  const client = await connect(await vaultsFile([]), db);
  try {
    const bad = await client.callTool({ name: "upsert_slack_task", arguments: { ...SLACK, replies: -1 } });
    assert.equal((bad as { isError?: boolean }).isError, true);
    assert.match(text(bad), /replies/);
    const ok = await client.callTool({ name: "list_vaults", arguments: {} });
    assert.notEqual((ok as { isError?: boolean }).isError, true);
  } finally {
    await client.close();
  }
});

test("upsert_slack_task reports summary_stale then accepts a summary", async () => {
  const db = join(await mkdtemp(join(tmpdir(), "srv-db-")), "slack-tasks.db");
  const client = await connect(await vaultsFile([]), db);
  try {
    const first = JSON.parse(text(await client.callTool({ name: "upsert_slack_task", arguments: SLACK })));
    assert.equal(first.summary_stale, true);
    const second = JSON.parse(text(await client.callTool({
      name: "upsert_slack_task",
      arguments: { ...SLACK, summary: "Waiting on vendor.", next_action: "Ping vendor on Monday" },
    })));
    assert.equal(second.summary_stale, false);
  } finally {
    await client.close();
  }
});

test("list_slack_tags returns the seeded tags", async () => {
  const db = join(await mkdtemp(join(tmpdir(), "srv-db-")), "slack-tasks.db");
  const client = await connect(await vaultsFile([]), db);
  try {
    const tags = JSON.parse(text(await client.callTool({ name: "list_slack_tags", arguments: {} })));
    assert.deepEqual(tags.map((t: { id: string }) => t.id), ["todo", "saved"]);
    assert.deepEqual(tags[0].reactions, ["loading", "loading1"]);
    assert.deepEqual(tags[0].columns, ["Todo", "In progress", "Blocked", "Done"]);
    assert.equal(tags[1].kind, "list");
  } finally {
    await client.close();
  }
});

test("get_slack_task returns a card by the number upsert reported, and errors for an unknown number", async () => {
  const db = join(await mkdtemp(join(tmpdir(), "srv-db-")), "slack-tasks.db");
  const client = await connect(await vaultsFile([]), db);
  try {
    const made = JSON.parse(text(await client.callTool({ name: "upsert_slack_task", arguments: { ...SLACK, summary: "Waiting on vendor.", next_action: "Ping vendor" } })));
    assert.equal(made.number, 1);
    const got = JSON.parse(text(await client.callTool({ name: "get_slack_task", arguments: { number: made.number } })));
    assert.equal(got.summary, "Waiting on vendor.");
    assert.equal(got.tag, "todo");
    const missing = await client.callTool({ name: "get_slack_task", arguments: { number: 99 } });
    assert.equal((missing as { isError?: boolean }).isError, true);
    assert.match(text(missing), /99/);
  } finally {
    await client.close();
  }
});

test("checklist tools: set_checked round trip and required fields", async () => {
  const v = await makeVault({ "checklists/a.md": "---\nchecklist: true\n---\n# A\n- [ ] one\n" }, { git: true });
  const db = join(await mkdtemp(join(tmpdir(), "srv-cl-")), "t.db");
  const client = await connect(await vaultsFile([v]), db);
  try {
    const ok = await client.callTool({ name: "set_checked", arguments: { path: "checklists/a.md", item: "one", checked: true } });
    assert.equal(JSON.parse(text(ok)).changed, true);
    assert.match(await readFile(join(v.path, "checklists/a.md"), "utf8"), /- \[x\] one/);
    const bad = await client.callTool({ name: "set_checked", arguments: { path: "checklists/a.md", item: "one" } });
    assert.equal((bad as { isError?: boolean }).isError, true);
    const list = JSON.parse(text(await client.callTool({ name: "list_checklists", arguments: {} })));
    assert.deepEqual(list, [{ path: "checklists/a.md", title: "A", done: 1, total: 1 }]);
  } finally {
    await client.close();
  }
});
