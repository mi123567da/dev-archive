import { createApiServer } from "./api.js";

const host = "127.0.0.1";
const port = Number(process.env.QQ_AGENT_PORT ?? 4318);

createApiServer().listen(port, host, () => {
  console.log(`QQ Agent Desk API listening on http://${host}:${port}`);
});
