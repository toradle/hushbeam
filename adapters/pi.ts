// Shared Pi and Oh My Pi extension. No SDK package or model credentials required.
import { client, envelope, listen } from "./client.mjs";

export default function install(pi: any) {
  if (!process.env.HUSHBEAM_TOKEN_FILE) return;
  let controller: AbortController | undefined;
  const request = client();
  pi.on("session_start", (_: unknown, ctx: any) => {
    if (ctx.agent?.kind === "sub" || ctx.isSubagent) return;
    controller?.abort();
    controller = new AbortController();
    void listen(
      request,
      async (event: any) => {
        await pi.sendUserMessage(envelope(event), { deliverAs: "followUp" });
      },
      controller.signal,
      (msg: string) => ctx.ui?.notify(msg, "warning"),
    );
  });
  pi.on("session_shutdown", () => controller?.abort());
  const str = { type: "string" };
  pi.registerTool({
    name: "hushbeam",
    label: "Hushbeam",
    description:
      "status lists peers. send or delegate with to,text. After delegating end your turn. A result automatically wakes you. Finish assignments with finish, task, status (completed or failed), text. Subscribe or unsubscribe by topic. Emit with topic,text. Invoke an allowed tool with tool,input.",
    parameters: {
      type: "object",
      required: ["op"],
      properties: {
        op: {
          type: "string",
          enum: [
            "status",
            "send",
            "delegate",
            "finish",
            "subscribe",
            "unsubscribe",
            "emit",
            "invoke",
          ],
        },
        to: str,
        text: str,
        task: str,
        status: str,
        topic: str,
        tool: str,
        input: { type: "object", additionalProperties: true },
      },
    },
    async execute(_id: string, args: object) {
      const result = await request(args);
      return {
        content: [{ type: "text", text: JSON.stringify(result) }],
        details: {},
      };
    },
  });
}
