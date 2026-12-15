const $ = (s) => document.querySelector(s);
const el = (tag, text) =>
  Object.assign(document.createElement(tag), { textContent: text });
let token,
  peer,
  me,
  last,
  session,
  refreshing = false;
async function api(op, fields = {}) {
  const response = await fetch("/v1", {
    method: "POST",
    headers: {
      authorization: "Bearer " + token,
      "content-type": "application/json",
    },
    body: JSON.stringify({ op, ...fields }),
  });
  const data = await response.json();
  if (!response.ok)
    throw Error(
      response.status === 401 ? "Check your access token" : data.error,
    );
  return data;
}
function error(err) {
  $("#error").textContent = err.message;
}
function draw() {
  const peers = session.agents.filter((a) => a.id !== me);
  if (!peer) peer = peers[0]?.id;
  $("nav").replaceChildren(
    ...peers.map((a) => {
      const item = el("button", a.id);
      if (a.recent) item.classList.add("recent");
      if (a.id === peer) item.classList.add("active");
      const count = session.events.filter(
        (e) => e.to === me && e.from === a.id && e.pending,
      ).length;
      if (count) item.append(el("small", count));
      item.onclick = () => {
        peer = a.id;
        draw();
      };
      return item;
    }),
  );
  $("#heading h1").textContent = peer ? "@" + peer : "No peers";
  $("#compose").hidden = !peer;
  const events = session.events.filter((e) => [e.from, e.to].includes(peer));
  $("#summary").textContent = events.length + " recent events";
  const key = JSON.stringify([peer, events]);
  if (last === key) return;
  last = key;
  const feed = $("#feed");
  feed.replaceChildren();
  if (!events.length)
    feed.append(
      el(
        "p",
        peer
          ? "Send a message or delegate a task to @" + peer + "."
          : "Add a teammate to connect.",
      ),
    );
  for (const e of events) {
    const row = document.createElement("article");
    row.append(
      el(
        "time",
        new Date(e.at).toLocaleTimeString([], {
          hour: "2-digit",
          minute: "2-digit",
        }),
      ),
      el("b", e.from === me ? "You" : "@" + e.from),
      el("small", "  ·  " + (e.topic || e.type)),
      el("div", e.text),
    );
    if (
      e.type === "task.assigned" &&
      e.to === me &&
      !events.some((x) => x.task === e.task && x.from === me)
    ) {
      for (const status of ["completed", "failed"]) {
        const btn = el("button", "Mark " + status);
        btn.onclick = async () => {
          const text = prompt("Result or failure summary");
          if (text)
            try {
              await api("finish", { task: e.task, status, text });
              await refresh();
            } catch (err) {
              error(err);
            }
        };
        row.append(btn);
      }
    }
    feed.append(row);
  }
  feed.scrollTop = feed.scrollHeight;
}
async function refresh() {
  if (refreshing) return;
  refreshing = true;
  try {
    session = await api("status", { history: true });
    me = session.id;
    $("#identity").textContent = "@" + me;
    $("#error").textContent = "";
    $("#login").hidden = true;
    $("main").hidden = $("#out").hidden = false;
    draw();
    const ids = session.events
      .filter((e) => e.pending && e.to === me && e.from === peer)
      .slice(0, 100)
      .map((e) => e.id);
    if (ids.length && document.visibilityState === "visible")
      await api("ack", { ids });
  } finally {
    refreshing = false;
  }
}
$("#login").onsubmit = async (e) => {
  e.preventDefault();
  token = $("#key").value.trim();
  $("#key").value = "";
  try {
    await refresh();
  } catch (err) {
    error(err);
  }
};
$("#out").onclick = () => location.reload();
$("#compose").onsubmit = async (e) => {
  e.preventDefault();
  const btn = $("#compose button");
  btn.disabled = true;
  try {
    await api($("#action").value, { to: peer, text: $("#text").value });
    $("#text").value = "";
    await refresh();
  } catch (err) {
    error(err);
  } finally {
    btn.disabled = false;
  }
};
setInterval(() => {
  if (me && !document.hidden) refresh().catch(error);
}, 3000);
