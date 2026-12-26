/// The extension that Pi loads. It lives in the source rather than in a resource file, so that it is
/// found the same way by `swift run` and inside the app bundle.
///
/// It runs inside the user's Pi, so it only ever listens: every handler returns right away, no error
/// gets out, and neither a missing nor a hung LiteIsland holds anything up. Its lines follow `HookWire`.
enum PiExtension {
    /// Tells our file from anyone else's.
    static let header = "// LiteIsland extension for Pi"

    static let source = header + #"""
    . Managed by the app, which overwrites any changes.

    import { execFile } from "node:child_process";
    import { connect } from "node:net";
    import { homedir } from "node:os";
    import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

    // LITEISLAND_SOCKET is meant for tests.
    const socketPath =
      process.env.LITEISLAND_SOCKET || `${homedir()}/Library/Application Support/LiteIsland/run/ipc.sock`;

    // More than a card can show, and little enough that no event exceeds the 256 KB limit of a line,
    // even if every character has to be escaped twice.
    const maxCharacters = 10_000;
    const maxNameCharacters = 500;

    // Inherited by every process that Pi starts, and visible to every session within this one.
    const sessionMarker = "LITEISLAND_PI_SESSION";

    function clip(text: string, length = maxCharacters): string {
      // Cutting an emoji in half would leave invalid Unicode behind.
      return text.slice(0, length).toWellFormed();
    }

    function textOf(content: any): string {
      if (typeof content === "string") return content;
      return content.filter((block: any) => block.type === "text").map((block: any) => block.text).join("\n\n");
    }

    // Pi replaces a skill command by the whole skill.
    function typedPrompt(text: string): string {
      return text.replace(/^<skill name="([^"]*)"[^>]*>[\s\S]*?\n<\/skill>\s*/, "/skill:$1 ");
    }

    export default function (pi: ExtensionAPI) {
      let ownsMarker = false;
      let isNested = false;
      let isWaiting = false;
      // The latest exchange goes along with every event, in case LiteIsland was started in between.
      let prompt: string | undefined;
      let reply: string | undefined;
      let stopReason: string | undefined;
      let errorMessage: string | undefined;
      let failedAt: number | undefined;

      let context: Record<string, unknown> | undefined;
      let queue: object[] = [];
      let isLookingUpTTY = false;
      let isSending = false;
      let isOver = false;
      let abandon: (() => void) | undefined;

      function on(name: string, handler: (event: any, ctx: any) => void) {
        (pi.on as any)(name, (event: any, ctx: any) => {
          try {
            handler(event, ctx);
          } catch {}
        });
      }

      // Not worth losing an event over, if a version of Pi does not know it.
      function sessionName(): string | undefined {
        try {
          return clip(pi.getSessionName() ?? "", maxNameCharacters) || undefined;
        } catch {
          return undefined;
        }
      }

      function send(eventName: string, ctx: any, fields: object = {}) {
        if (isNested) return;
        const payload = {
          session_id: ctx.sessionManager.getSessionId(),
          cwd: ctx.cwd,
          session_name: sessionName(),
          model: ctx.model?.id,
          prompt,
          reply,
          ...fields,
        };
        queue.push({ agent: "pi", eventName, capturedAt: Date.now(), payloadJSON: JSON.stringify(payload) });
        if (context) deliver();
        else captureContext();
      }

      function captureContext() {
        if (isLookingUpTTY) return;
        isLookingUpTTY = true;
        const env = process.env;
        const captured: Record<string, unknown> = {
          hostPID: process.pid,
          bundleIdentifier: env.__CFBundleIdentifier || undefined,
          terminalProgram: env.TERM_PROGRAM || undefined,
          tmuxPane: env.TMUX_PANE || undefined,
          tmuxSocket: env.TMUX?.split(",")[0] || undefined,
          ghosttySurfaceID: env.GHOSTTY_SURFACE_ID || undefined,
        };
        try {
          captured.cwd = process.cwd();
        } catch {}
        const finish = (tty?: string) => {
          captured.tty = tty;
          context = captured;
          deliver();
        };
        try {
          execFile("/bin/ps", ["-o", "tty=", "-p", `${process.pid}`], { timeout: 1000 }, (_error, output) => {
            const name = `${output}`.trim();
            finish(name.startsWith("tty") ? `/dev/${name}` : undefined);
          });
        } catch {
          finish();
        }
      }

      // One connection at a time keeps the events in order.
      function deliver() {
        if (isSending || isOver || queue.length === 0) return;
        const lines = queue.map((event) => JSON.stringify({ ...event, context }) + "\n").join("");
        queue = [];
        isSending = true;
        try {
          const socket = connect(socketPath);
          abandon = () => socket.destroy();
          const timeout = setTimeout(abandon, 1000);
          // Pi may exit at any time.
          timeout.unref();
          socket.unref();
          socket.on("error", () => {});
          socket.on("close", () => {
            clearTimeout(timeout);
            isSending = false;
            deliver();
          });
          socket.write(lines, () => socket.destroy());
        } catch {
          isSending = false;
        }
      }

      on("session_start", (_event, ctx) => {
        // Subagents run in the background of another session, as processes or within this one. A
        // terminal interface is always the user's own, whatever it was started from.
        isNested = ctx.mode !== "tui" && process.env[sessionMarker] !== undefined;
        if (isNested) return;
        ownsMarker = true;
        process.env[sessionMarker] = "1";
      });

      on("session_shutdown", (event, ctx) => {
        if (ownsMarker) delete process.env[sessionMarker];
        // Reloading extensions keeps the session.
        if (event.reason !== "reload") send("session_shutdown", ctx);
        // An unfinished write keeps Pi from exiting, even on an unreferenced socket.
        setTimeout(() => {
          isOver = true;
          abandon?.();
        }, 100).unref();
      });

      // Also starts every automatic retry.
      on("agent_start", (_event, ctx) => {
        stopReason = undefined;
        errorMessage = undefined;
        failedAt = undefined;
        send("agent_start", ctx);
      });

      on("message_end", (event, ctx) => {
        const { role, content } = event.message;
        if (role === "user") {
          prompt = clip(typedPrompt(textOf(content)));
          reply = undefined;
        } else if (role === "assistant") {
          reply = clip(textOf(content)) || reply;
          stopReason = event.message.stopReason;
          errorMessage = event.message.errorMessage;
          failedAt = stopReason === "error" ? Date.now() : undefined;
        } else {
          return;
        }
        send("message_end", ctx, { role });
      });

      // Pi makes room in the context instead of waiting for a retry.
      on("session_before_compact", () => {
        failedAt = undefined;
      });

      on("model_select", (_event, ctx) => send("model_select", ctx));
      on("session_info_changed", (_event, ctx) => send("session_info_changed", ctx));

      on("ui_prompt_start", (_event, ctx) => {
        // Between turns, the user has opened the dialog with a command.
        if (ctx.isIdle()) return;
        isWaiting = true;
        send("ui_prompt_start", ctx);
      });

      on("ui_prompt_end", (_event, ctx) => {
        if (!isWaiting) return;
        isWaiting = false;
        send("ui_prompt_end", ctx);
      });

      // Pi does not count a retry that the user cancelled as aborted. But it has set the failed attempt
      // aside for the retry, and some time has passed. Without the latter, it is an error that Pi knew
      // no way out of, such as a full context with nothing to compact.
      function hasCancelledRetry(ctx: any): boolean {
        return (
          failedAt !== undefined &&
          Date.now() - failedAt > 100 &&
          ctx.sessionManager.getLeafEntry()?.type === "context_edit"
        );
      }

      // Unlike agent_end, this comes only once Pi will not go on by itself.
      on("agent_settled", (event, ctx) => {
        isWaiting = false;
        send("agent_settled", ctx, {
          aborted: event.aborted,
          reason: stopReason,
          error: errorMessage && clip(errorMessage),
          retry_cancelled: hasCancelledRetry(ctx),
        });
      });
    }

    """#
}
