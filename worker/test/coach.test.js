import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

import worker from "../src/index.js";

const phrases = JSON.parse(
  readFileSync(new URL("../../shared/safety_phrases.json", import.meta.url), "utf8"),
);
let installs = 0;

/** Builds a Workers AI style SSE stream, one frame per payload. */
function aiStream(payloads) {
  const encoder = new TextEncoder();
  return new ReadableStream({
    start(controller) {
      for (const p of payloads) {
        controller.enqueue(encoder.encode(`data: ${JSON.stringify(p)}\n\n`));
      }
      controller.enqueue(encoder.encode("data: [DONE]\n\n"));
      controller.close();
    },
  });
}

/** Fake AI binding: records every call and answers per model order. */
function fakeAi(...answers) {
  const calls = [];
  return {
    calls,
    async run(model, options) {
      calls.push({ model, options });
      const answer = answers[calls.length - 1];
      if (answer instanceof Error) throw answer;
      return answer;
    },
  };
}

function turn(ai, body) {
  return worker.fetch(
    new Request("https://worker.test/coach/turn", {
      method: "POST",
      body: JSON.stringify({ install_id: `test-${installs++}`, ...body }),
    }),
    { AI: ai },
  );
}

/** Reads an SSE response into { event: [data, ...] }. */
async function events(response) {
  const out = {};
  for (const frame of (await response.text()).split("\n\n").filter(Boolean)) {
    const [, event, data] = frame.match(/^event: (\w+)\ndata: (.*)$/);
    (out[event] ||= []).push(JSON.parse(data));
  }
  return out;
}

const spoken = (e) => (e.delta || []).map((d) => d.text).join("");

test("safety phrases answer with the right route and never reach the model", async () => {
  for (const [kind, number] of [["crisis", "988"], ["medical", "911"]]) {
    for (const phrase of phrases[kind]) {
      const ai = fakeAi();
      const body = await (await turn(ai, { transcript: phrase, stream: false })).json();
      assert.equal(body.crisis, true, phrase);
      assert.equal(body.kind, kind, phrase);
      assert.match(body.text, new RegExp(number), phrase);
      assert.equal(ai.calls.length, 0, phrase);
    }
  }
});

test("ordinary talk reaches the model", async () => {
  for (const phrase of phrases.none) {
    const ai = fakeAi({ response: "I hear you." });
    const body = await (await turn(ai, { transcript: phrase, stream: false })).json();
    assert.equal(body.text, "I hear you.", phrase);
  }
});

test("a model that streams no words hands over to the fallback model", async () => {
  const ai = fakeAi(
    aiStream([{ choices: [{ delta: { reasoning: "thinking..." } }] }]),
    aiStream([{ response: "I am " }, { response: "right here." }]),
  );
  const e = await events(await turn(ai, { transcript: "rough day" }));
  assert.equal(spoken(e), "I am right here.");
  assert.equal(ai.calls.length, 2);
});

test("no words from any model steps down instead of ending in silence", async () => {
  const response = await turn(fakeAi(aiStream([]), aiStream([])), { transcript: "rough day" });
  assert.equal(response.status, 503);
  assert.equal((await response.json()).step_down, true);
});

test("a last frame without a trailing blank line is still spoken", async () => {
  const stream = new Response('data: {"response":"Hey."}\n\ndata: {"response":" You okay?"}').body;
  const e = await events(await turn(fakeAi(stream), { transcript: "hello" }));
  assert.equal(spoken(e), "Hey. You okay?");
});

test("the model sees alternating turns and the current message once", async () => {
  const ai = fakeAi({ response: "ok" });
  await turn(ai, {
    transcript: "it was my boss",
    stream: false,
    recent_turns: [
      { role: "assistant", text: "Hey." },
      { role: "user", text: "craving" },
      { role: "user", text: "bad one" },
      { role: "assistant", text: "What set it off?" },
      { role: "user", text: "it was my boss" },
    ],
  });
  assert.deepEqual(ai.calls[0].options.messages.slice(1), [
    { role: "user", content: "craving\nbad one" },
    { role: "assistant", content: "What set it off?" },
    { role: "user", content: "it was my boss" },
  ]);
});

test("what the person asked the coach to remember reaches the model", async () => {
  const ai = fakeAi({ response: "ok" });
  await turn(ai, {
    transcript: "hi",
    stream: false,
    persona: { my_why: "my daughter", my_triggers: "payday", what_helps: "fishing" },
  });
  const system = ai.calls[0].options.messages[0].content;
  for (const fact of ["my daughter", "payday", "fishing"]) assert.ok(system.includes(fact), fact);
});
