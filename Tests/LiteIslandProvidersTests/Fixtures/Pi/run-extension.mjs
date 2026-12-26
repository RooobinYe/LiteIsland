// Runs the extension outside of Pi: node run-extension.mjs <extension.ts> <scenario>
import { pathToFileURL } from "node:url";

const [, , extension, scenario] = process.argv;
const { default: load } = await import(pathToFileURL(extension));

const handlers = {};
let sessionName;
function start() {
  load({
    on: (name, handler) => (handlers[name] = handler),
    // The other scenarios stand for a version of Pi that does not know it yet.
    ...(scenario === "named" && { getSessionName: () => sessionName }),
  });
}
start();

const ctx = {
  mode: "tui",
  cwd: "/Users/me/Projects/demo",
  model: { id: "mock-one" },
  isIdle: () => false,
  sessionManager: { getSessionId: () => "s", getLeafEntry: () => ({ type: "message" }) },
};

function emit(name, event = {}) {
  const started = performance.now();
  const result = handlers[name](event, ctx);
  // Pi waits for whatever a handler returns.
  if (result !== undefined) console.log(`${name} returned something`);
  // Whoever waits for a hung LiteIsland takes forever. Merely starting a process can take more than
  // 50 ms on a busy machine.
  if (performance.now() - started > 500) console.log(`${name} took too long`);
}

function message(role, text, more = {}) {
  emit("message_end", { message: { role, content: [{ type: "text", text }], ...more } });
}

function turn(prompt, reply) {
  emit("agent_start");
  message("user", prompt);
  message("assistant", reply, { stopReason: "stop" });
  emit("agent_settled", { aborted: false });
}

const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

switch (scenario) {
  case "turns":
    emit("session_start");
    for (let i = 0; i < 25; i++) turn(`Prompt ${i}`, `Reply ${i}`);
    await pause(200);
    turn(`<skill name="review" location="/a/SKILL.md">\nReferences are relative to /a.\n\nBody\n</skill>\n\nthis file`, "Fine");
    break;
  case "longest":
    emit("session_start");
    // From here on, every event is sent by itself, and none may overtake a larger one.
    emit("agent_start");
    await pause(200);
    // Escaped twice, a control character takes 7 bytes. The cut falls into an emoji.
    turn("\u0001".repeat(1e6), "\u0001".repeat(9_999) + "😀".repeat(1e6));
    break;
  case "nested":
    ctx.mode = "json";
    emit("session_start");
    turn("Nested", "Reply");
    emit("session_shutdown", { reason: "quit" });
    // Another Pi, which has inherited the environment.
    start();
    ctx.mode = "tui";
    emit("session_start");
    turn("Own terminal", "Reply");
    break;
  case "named":
    emit("session_start");
    emit("agent_start");
    sessionName = "Tidy up";
    emit("session_info_changed");
    sessionName = "x".repeat(1e6);
    emit("message_end", { message: { role: "toolResult", content: [] } });
    emit("agent_settled", { aborted: true });
    break;
  case "malformed":
    emit("session_start");
    emit("message_end");
    emit("message_end", { message: { role: "assistant" } });
    ctx.sessionManager = undefined;
    turn("Prompt", "Reply");
    emit("session_shutdown");
    break;
}
await pause(300);

// Nothing may keep the process alive once Pi is done, not even a delivery that hangs.
const finished = performance.now();
if (scenario === "turns") emit("session_shutdown", { reason: "quit" });
process.on("exit", () => {
  if (performance.now() - finished > 500) console.log("The process was kept alive");
});
