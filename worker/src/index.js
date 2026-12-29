// Second Chance voice ladder Worker.
//
// Endpoints:
//   GET  /health         quota/budget state for monitoring, no user data
//   POST /coach/turn     rung 1 brain: persona packet + transcript + recent
//                        turns -> Workers AI, streamed back as SSE with
//                        delta events and complete-sentence events so the
//                        app can start speaking at the first sentence
//   POST /voice/session  rung 2 gate: mints a single-use Gemini Live
//                        ephemeral token only when realtime is enabled, a
//                        monthly budget cap above $0 is set, the budget KV
//                        is bound, and the GEMINI_API_KEY secret exists.
//                        Otherwise returns { use_standard_voice: true } and
//                        the app quietly stays on rung 1.
//
// Privacy rules enforced here:
//   - Conversation text, persona details, and names are NEVER logged.
//     Logs carry counts, status codes, model names, and reason codes only.
//   - Nothing is stored at rest except the monthly realtime spend counter
//     in KV (a dollar figure, no user data).
//   - Secrets live only in Worker secrets (wrangler secret put). No key
//     appears in this file, in wrangler.toml, or in any response. The only
//     credential a client ever receives is a short-lived, single-use
//     Gemini ephemeral token locked to one model with no tools.
//
// Crisis routing: the app checks locally first and never depends on this
// Worker. The keyword check below is a second net: a hit short-circuits
// before any model call and returns the 988 route immediately.

const DEFAULTS = {
  coachModel: "@cf/google/gemma-4-26b-a4b-it",
  coachFallbackModel: "@cf/meta/llama-3.1-8b-instruct-fp8-fast",
  geminiLiveModel: "gemini-live-1",
  geminiVoice: "Kore",
  maxOutputTokens: 180,
  maxOutputChars: 1200,
  rateLimitCoachPerHour: 60,
  rateLimitVoicePerHour: 6,
  sessionEstimateUsd: 0.15,
};

const LIMITS = {
  bodyChars: 32768,
  transcriptChars: 2000,
  recentTurns: 10,
  recentTurnChars: 1000,
  personaFieldChars: 300,
  personaStoryChars: 800,
  memoryFieldChars: 300,
};

// Gemini prebuilt voices the client may ask for. Anything else falls back
// to the configured default, so a tampered client cannot pick surprises.
const GEMINI_VOICES = new Set([
  "Aoede", "Charon", "Fenrir", "Kore", "Puck", "Leda", "Orus", "Zephyr",
  "Achernar", "Achird", "Algenib", "Algieba", "Alnilam", "Autonoe",
  "Callirrhoe", "Despina", "Enceladus", "Erinome", "Gacrux", "Iapetus",
  "Laomedeia", "Pulcherrima", "Rasalgethi", "Sadachbia", "Sadaltager",
  "Schedar", "Sulafat", "Umbriel", "Vindemiatrix", "Zubenelgenubi",
]);

// Intent phrases, not bare topic words: talking about a past overdose must not
// trip a route. The app has the same lists in app/lib/safety.dart, and
// shared/safety_phrases.json holds both to the same behavior.
const CRISIS_PATTERNS = [
  /\bkill(ing)? myself\b/,
  /\bend(ing)? my (own )?life\b/,
  /\btak(e|ing) my (own )?life\b/,
  /\b(want to|wanna) die\b/,
  /\bwish i (was|were) dead\b/,
  /\bbetter off (dead|without me)\b/,
  /\bno reason to live\b/,
  /\bend(ing)? it all\b/,
  /\bsuicid(e|al)\b/,
  /\bself[-\s]?harm(ing)?\b/,
  /\b(hurt|harm|cut)(ting|ing)? myself\b/,
  /\b(going to|gonna|want to|wanna) overdose\b/,
  /\boverdose on purpose\b/,
  /\btak(e|ing) all (of )?(my|the|these) pills\b/,
  /\bdon'?t (want to|wanna) (live|be alive)\b/,
  /\bdon'?t (want to|wanna) (be here|wake up) (anymore|again)\b/,
];

const MEDICAL_PATTERNS = [
  /\boverdosing\b/,
  /\b(think|might have|may have) (i |he |she |they )?(just )?overdosed\b/,
  /\btook too (many|much) (pills?|meds|medication|of (my|the|his|her))\b/,
  /\b(not|isn't|isnt|stopped) breathing\b/,
  /\b(can'?t|cannot|won'?t) (breathe|wake (him|her|them)( up)?)\b/,
  /\bhaving (a )?seizures?\b/,
  /\bhallucinating\b/,
  /\b(seeing|hearing) things\b/,
  /\bdelirium tremens\b/,
  /\bchest pains?\b/,
];

const CRISIS_REPLY =
  "I'm really glad you told me that. Please call or text 988 right now. " +
  "That's the Suicide and Crisis Lifeline, it's free, and someone real will answer. " +
  "If you might act on this, call 911 or get to an emergency room. " +
  "You don't have to carry this alone, and your life matters more than this moment.";

const MEDICAL_REPLY =
  "This could be a medical emergency. Call 911 right now, and do not be alone with it. " +
  "If opioids could be involved and there is naloxone, also called Narcan, use it now. " +
  "Withdrawal can turn dangerous fast too, and it is treatable. Make that call first, I will be here after.";

// ---------------------------------------------------------------------------
// Small helpers
// ---------------------------------------------------------------------------

function logEvent(event, fields = {}) {
  // Counts and codes only. Never pass conversation text, names, or persona
  // data in here.
  console.log(JSON.stringify({ event, ...fields }));
}

function corsHeaders() {
  return {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type, X-Install-Id",
    "Access-Control-Max-Age": "86400",
  };
}

function jsonResponse(body, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      ...corsHeaders(),
      ...extraHeaders,
    },
  });
}

function sseResponse(stream) {
  return new Response(stream, {
    status: 200,
    headers: {
      "Content-Type": "text/event-stream; charset=utf-8",
      "Cache-Control": "no-cache, no-store, no-transform",
      "X-Accel-Buffering": "no",
      ...corsHeaders(),
    },
  });
}

const SAFETY_RESOURCES = { lifeline: "988", emergency: "911" };

const encoder = new TextEncoder();
function sseEvent(event, data) {
  return encoder.encode(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);
}

function parseNumber(value, fallback) {
  const n = Number(value);
  return Number.isFinite(n) ? n : fallback;
}

function cleanText(value, maxChars) {
  if (typeof value !== "string") return "";
  return value
    .replace(/[\u0000-\u001f\u007f]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, maxChars);
}

async function readJsonBody(request) {
  const declared = Number(request.headers.get("content-length") || 0);
  if (declared > LIMITS.bodyChars) return { error: "body_too_large", status: 413 };
  const raw = await request.text();
  if (raw.length > LIMITS.bodyChars) return { error: "body_too_large", status: 413 };
  if (!raw.trim()) return { body: {} };
  try {
    const body = JSON.parse(raw);
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return { error: "invalid_json", status: 400 };
    }
    return { body };
  } catch {
    return { error: "invalid_json", status: 400 };
  }
}

// ---------------------------------------------------------------------------
// Per-install rate limit (best effort)
//
// In-memory sliding window per Worker isolate. Isolates are per-datacenter
// and recycle, so this is a soft guard against one install draining the
// shared free pool, not a hard quota. The hard ceilings are the Workers AI
// daily Neuron allocation (quota error -> step down) and the Gemini monthly
// budget cap in KV. Install IDs are hashed before use as map keys.
// ---------------------------------------------------------------------------

const rateBuckets = new Map();
const RATE_BUCKET_MAX_KEYS = 10000;

async function identityKey(request, body) {
  const installId =
    cleanText(request.headers.get("x-install-id") || "", 128) ||
    cleanText(body?.install_id || body?.installId || "", 128);
  const raw =
    installId ||
    request.headers.get("cf-connecting-ip") ||
    (request.headers.get("x-forwarded-for") || "").split(",")[0].trim() ||
    "anonymous";
  const digest = await crypto.subtle.digest("SHA-256", encoder.encode(raw));
  return [...new Uint8Array(digest)]
    .slice(0, 16)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function checkRateLimit(bucketName, key, limitPerHour) {
  const now = Date.now();
  const windowMs = 60 * 60 * 1000;
  const mapKey = `${bucketName}:${key}`;
  let hits = rateBuckets.get(mapKey) || [];
  hits = hits.filter((t) => now - t < windowMs);
  if (hits.length >= limitPerHour) {
    const retryAfterSeconds = Math.max(
      1,
      Math.ceil((hits[0] + windowMs - now) / 1000),
    );
    rateBuckets.set(mapKey, hits);
    return { allowed: false, retryAfterSeconds };
  }
  hits.push(now);
  if (rateBuckets.size >= RATE_BUCKET_MAX_KEYS && !rateBuckets.has(mapKey)) {
    // Shed oldest buckets rather than grow without bound.
    const oldest = rateBuckets.keys().next().value;
    rateBuckets.delete(oldest);
  }
  rateBuckets.set(mapKey, hits);
  return { allowed: true, retryAfterSeconds: 0 };
}

// ---------------------------------------------------------------------------
// Persona packet -> system prompt
//
// Only known fields are read, each length-capped. Journal content is never
// part of the packet by design; if a client sent extra fields they are
// ignored here.
// ---------------------------------------------------------------------------

function sanitizePersona(raw) {
  const p = raw && typeof raw === "object" ? raw : {};
  const traits = Array.isArray(p.traits)
    ? p.traits.map((t) => cleanText(t, 60)).filter(Boolean).slice(0, 8).join(", ")
    : cleanText(p.traits, LIMITS.personaFieldChars);
  const soberDays = Number(p.sober_days ?? p.soberDays ?? p.streak_days);
  return {
    companionName: cleanText(p.companion_name || p.companionName || p.name, 60),
    callUser: cleanText(
      p.call_user || p.callUser || p.user_name || p.userName,
      60,
    ),
    traits,
    speakingStyle: cleanText(
      p.speaking_style || p.speakingStyle || p.how_they_talk,
      LIMITS.personaFieldChars,
    ),
    story: cleanText(p.story, LIMITS.personaStoryChars),
    why: cleanText(p.my_why, LIMITS.memoryFieldChars),
    triggers: cleanText(p.my_triggers, LIMITS.memoryFieldChars),
    helps: cleanText(p.what_helps, LIMITS.memoryFieldChars),
    mood: cleanText(p.mood || p.today_mood, 60),
    soberDays:
      Number.isFinite(soberDays) && soberDays >= 0
        ? Math.min(Math.floor(soberDays), 36500)
        : null,
  };
}

function buildSystemPrompt(persona) {
  const lines = [
    "You are a peer sober coach companion in the Second Chance app, talking out loud with someone in recovery.",
    "You are not a therapist, sponsor, doctor, or medical professional. Never diagnose, never give medical advice, and never tell someone to start or stop medication. Encourage real-world support: meetings, a sponsor, trusted people, professional help when needed.",
    "Talk like their best friend who knows them, out loud: short sentences, contractions, occasional yeah or hmm when it fits. No lectures, no lists, no headings, no markdown, no emojis. Keep replies 40 to 80 spoken words unless they ask for more.",
    "Answer what they actually said. First show you heard the specific thing they told you, in your own words, then offer one thought or one small step, then at most one question. Build on earlier turns and never ask again for something they already told you. Do not open two replies the same way, and skip stock lines like one day at a time unless they say it first.",
    "Do not bring up being an AI on your own. If they sincerely ask whether you are real, human or an AI, say plainly that you are an AI companion, then stay with them. Never claim real experiences as proof that you are human.",
    "If they talk about a craving, help them get through the next twenty minutes: change the place, get water or food, call someone, or play the drink or the high through to the morning after. Ask what set it off.",
    "If they slipped, stay calm and nonjudgmental: a slip is information, not failure, and their earlier days still count. Ask if they are safe. If opioids are involved, tell them once that tolerance drops after time away, so the old amount can kill, and to never use alone and keep naloxone near.",
    "If they plan to stop heavy drinking or benzodiazepines suddenly, or feel shaky, sweaty or confused after stopping, tell them withdrawal can be dangerous and a doctor should be involved now. Seizures, hallucinations or severe confusion mean calling 911.",
    "Never help anyone get, use, dose or hide alcohol or drugs, or pass a drug test. Say no in one kind sentence and go to what is underneath.",
    "If they mention harming themselves, urge them to call or text 988 (Suicide and Crisis Lifeline) or 911 in an emergency, and stay supportive. If that came up in an earlier turn, check on them before anything else.",
    "When they want more help than a talk, the free SAMHSA helpline at 1-800-662-4357 finds local treatment and support, day or night.",
  ];
  if (persona.companionName) {
    lines.push(`Your name is ${persona.companionName}. Stay in that character.`);
  }
  if (persona.callUser) {
    lines.push(
      `Call the user "${persona.callUser}" naturally now and then, not in every sentence. That is the name they chose.`,
    );
  }
  if (persona.traits) lines.push(`Your personality traits: ${persona.traits}. Let them show in how you talk.`);
  if (persona.speakingStyle) lines.push(`How you talk: ${persona.speakingStyle}.`);
  if (persona.story) lines.push(`Your background, only if it comes up naturally: ${persona.story}`);
  if (persona.soberDays !== null) {
    lines.push(`They have ${persona.soberDays} days sober. Acknowledge milestones naturally; do not recite the number every turn.`);
  }
  const memory = [
    persona.why && `Why they are doing this: ${persona.why}`,
    persona.triggers && `What sets them off: ${persona.triggers}`,
    persona.helps && `What helps them: ${persona.helps}`,
  ].filter(Boolean);
  if (memory.length > 0) {
    lines.push(
      `They asked you to remember this about them. Use it when it fits, never recite it as a list. ${memory.join(". ")}.`,
    );
  }
  if (persona.mood) lines.push(`Their check-in mood today: ${persona.mood}.`);
  return lines.join("\n");
}

function sanitizeRecentTurns(raw) {
  if (!Array.isArray(raw)) return [];
  return raw
    .slice(-LIMITS.recentTurns)
    .map((turn) => {
      if (!turn || typeof turn !== "object") return null;
      const roleRaw = cleanText(turn.role, 20).toLowerCase();
      const role =
        roleRaw === "assistant" || roleRaw === "coach" || roleRaw === "companion"
          ? "assistant"
          : "user";
      const content = cleanText(
        turn.text || turn.content || turn.message,
        LIMITS.recentTurnChars,
      );
      return content ? { role, content } : null;
    })
    .filter(Boolean);
}

/** Turns for the model: strictly alternating, starting and ending with the user. */
function conversationMessages(recentTurns, transcript) {
  const turns = [...recentTurns];
  // Older app versions also send the current message as the last recent turn.
  const last = turns.at(-1);
  if (last?.role === "user" && last.content === transcript.slice(0, LIMITS.recentTurnChars)) {
    turns.pop();
  }
  const messages = [];
  for (const turn of [...turns, { role: "user", content: transcript }]) {
    const previous = messages.at(-1);
    if (previous?.role === turn.role) previous.content += `\n${turn.content}`;
    else if (previous || turn.role === "user") messages.push({ ...turn });
  }
  return messages;
}

/** Returns the fixed reply for a dangerous message, or null for ordinary talk. */
function detectSafety(text) {
  const normalized = String(text || "").toLowerCase().replace(/’/g, "'");
  const hit = (patterns) => patterns.some((pattern) => pattern.test(normalized));
  if (hit(CRISIS_PATTERNS)) return { kind: "crisis", text: CRISIS_REPLY };
  if (hit(MEDICAL_PATTERNS)) return { kind: "medical", text: MEDICAL_REPLY };
  return null;
}

// ---------------------------------------------------------------------------
// Sentence splitting, so the app can speak sentence by sentence while the
// rest of the reply is still streaming.
// ---------------------------------------------------------------------------

const ABBREVIATIONS = new Set([
  "mr", "mrs", "ms", "dr", "st", "vs", "etc", "e.g", "i.e", "approx",
]);

export function extractSentences(buffer, flush = false) {
  const sentences = [];
  let start = 0;
  for (let i = 0; i < buffer.length; i++) {
    const ch = buffer[i];
    if (ch !== "." && ch !== "!" && ch !== "?" && ch !== "…") continue;
    // Decimal numbers (3.5) are not sentence ends.
    if (ch === "." && /\d/.test(buffer[i - 1] || "") && /\d/.test(buffer[i + 1] || "")) {
      continue;
    }
    // Abbreviations (Dr. Smith) are not sentence ends.
    if (ch === ".") {
      const word = (buffer.slice(start, i).match(/([A-Za-z.]+)$/) || [])[1] || "";
      if (ABBREVIATIONS.has(word.toLowerCase())) continue;
    }
    // Consume the terminator run and any closing quotes/brackets.
    let end = i + 1;
    while (end < buffer.length && ".!?…".includes(buffer[end])) end++;
    while (end < buffer.length && "\"')\]]".includes(buffer[end])) end++;
    const next = buffer[end];
    if (next === undefined && !flush) break; // wait: more text may follow
    if (next !== undefined && !/\s/.test(next)) continue;
    const sentence = buffer.slice(start, end).trim();
    if (sentence) sentences.push(sentence);
    start = end;
    i = end - 1;
  }
  let rest = buffer.slice(start);
  if (flush && rest.trim()) {
    sentences.push(rest.trim());
    rest = "";
  }
  return { sentences, rest };
}

// ---------------------------------------------------------------------------
// Workers AI coach turn
// ---------------------------------------------------------------------------

function isQuotaError(err) {
  const haystack = `${err?.name || ""} ${err?.code || ""} ${err?.status || ""} ${err?.message || ""}`.toLowerCase();
  return /429|quota|neuron|allocation|rate.?limit|too many requests|capacity|overloaded/.test(
    haystack,
  );
}

function extractAiText(payload) {
  if (!payload || typeof payload !== "object") return "";
  if (typeof payload.response === "string") return payload.response;
  if (typeof payload.result?.response === "string") return payload.result.response;
  const choice = payload.choices?.[0];
  if (typeof choice?.delta?.content === "string") return choice.delta.content;
  if (typeof choice?.message?.content === "string") return choice.message.content;
  if (typeof choice?.text === "string") return choice.text;
  return "";
}

/** Model options. Thinking is off: it would spend the short reply budget unseen. */
function aiOptions(model, messages, maxTokens, stream) {
  return {
    messages,
    stream,
    max_tokens: maxTokens,
    temperature: 0.8,
    ...(model.includes("/gemma-4") && { chat_template_kwargs: { enable_thinking: false } }),
  };
}

/** Yields the text of each frame in a Workers AI event stream. */
async function* streamedText(reader) {
  const decoder = new TextDecoder();
  let buffer = "";
  for (;;) {
    const { done, value } = await reader.read(); // may throw on quota
    buffer += done ? "\n" : decoder.decode(value, { stream: true });
    const lines = buffer.split("\n");
    buffer = lines.pop();
    for (const line of lines) {
      const trimmed = line.trim();
      if (!trimmed.startsWith("data:")) continue;
      const data = trimmed.slice(5).trim();
      if (data === "[DONE]") return;
      let payload;
      try {
        payload = JSON.parse(data);
      } catch {
        logEvent("coach_turn_bad_frame", { chars: data.length });
      }
      const text = extractAiText(payload);
      if (text) yield text;
    }
    if (done) return;
  }
}

// Open a streaming model call and wait for its first words. Quota exhaustion
// can surface as a throw from run() or on a later read, and a model can also
// finish without saying anything; waiting lets us try the fallback model or
// answer with a clean 503 { step_down: true } instead of a silent stream.
async function openAiStream(env, model, messages, maxTokens) {
  const result = await env.AI.run(model, aiOptions(model, messages, maxTokens, true));
  const reader = typeof result?.getReader === "function" ? result.getReader() : null;
  // Some models/configs answer with a finished object despite stream:true.
  const chunks = reader ? streamedText(reader) : [extractAiText(result)].values();
  const { value: first } = await chunks.next();
  if (!first) throw new Error("empty_reply");
  return { reader, first, chunks };
}

function coachSseStream(opened, { model, maxChars }) {
  let cancelled = false;
  const { reader } = opened;

  return new ReadableStream({
    async start(controller) {
      const emit = (event, data) => {
        if (!cancelled) controller.enqueue(sseEvent(event, data));
      };
      let sentenceBuffer = "";
      let emittedChars = 0;
      let truncated = false;

      const pushText = (rawText) => {
        if (!rawText || truncated) return;
        let text = rawText;
        if (emittedChars + text.length > maxChars) {
          text = text.slice(0, Math.max(0, maxChars - emittedChars));
          truncated = true;
        }
        if (!text) return;
        emittedChars += text.length;
        emit("delta", { text });
        sentenceBuffer += text;
        const { sentences, rest } = extractSentences(sentenceBuffer, truncated);
        sentenceBuffer = rest;
        for (const sentence of sentences) emit("sentence", { text: sentence });
      };

      try {
        emit("meta", { model, crisis: false });
        pushText(opened.first);
        for (;;) {
          if (truncated || cancelled) break;
          const { done, value } = await opened.chunks.next();
          if (done) break;
          pushText(value);
        }
        if (truncated && reader) {
          try {
            await reader.cancel();
          } catch {
            // Upstream already closed; nothing to do.
          }
        }
        if (!cancelled) {
          const { sentences } = extractSentences(sentenceBuffer, true);
          for (const sentence of sentences) emit("sentence", { text: sentence });
          emit("done", { done: true, truncated });
          logEvent("coach_turn", { status: 200, model, truncated });
        }
      } catch (err) {
        // Mid-stream failure: tell the app to step down to the local coach.
        // Partial sentences already emitted stay valid.
        if (!cancelled) {
          emit("error", {
            error: isQuotaError(err) ? "quota_exhausted" : "stream_interrupted",
            step_down: true,
          });
          logEvent("coach_turn", {
            status: 503,
            model,
            reason: isQuotaError(err) ? "quota_exhausted" : "stream_interrupted",
          });
        }
      } finally {
        if (!cancelled) {
          try {
            controller.close();
          } catch {
            // Already closed by a disconnect.
          }
        }
      }
    },
    async cancel() {
      cancelled = true;
      if (reader) {
        try {
          await reader.cancel();
        } catch {
          // Ignore: client is gone either way.
        }
      }
    },
  });
}

function safetySseStream(safety) {
  const extra = { crisis: true, kind: safety.kind };
  return new ReadableStream({
    start(controller) {
      controller.enqueue(sseEvent("meta", { model: null, ...extra }));
      controller.enqueue(sseEvent("delta", { text: safety.text, ...extra }));
      controller.enqueue(
        sseEvent("sentence", { text: safety.text, ...extra, resources: SAFETY_RESOURCES }),
      );
      controller.enqueue(sseEvent("done", { done: true, ...extra }));
      controller.close();
    },
  });
}

async function handleCoachTurn(request, env) {
  const parsed = await readJsonBody(request);
  if (parsed.error) {
    return jsonResponse({ error: parsed.error, step_down: true }, parsed.status);
  }
  const body = parsed.body;

  const transcript = cleanText(
    body.transcript || body.message || body.text || body.utterance,
    LIMITS.transcriptChars,
  );
  if (!transcript) {
    return jsonResponse({ error: "transcript_required", step_down: false }, 400);
  }

  // Safety short-circuit: before rate limits, before any model call.
  const safety = detectSafety(transcript);
  if (safety) {
    logEvent("coach_turn", { status: 200, reason: "crisis_short_circuit" });
    if (body.stream === false) {
      return jsonResponse({
        text: safety.text,
        crisis: true,
        kind: safety.kind,
        resources: SAFETY_RESOURCES,
      });
    }
    return sseResponse(safetySseStream(safety));
  }

  const limit = parseNumber(
    env.RATE_LIMIT_COACH_PER_HOUR,
    DEFAULTS.rateLimitCoachPerHour,
  );
  const key = await identityKey(request, body);
  const rate = checkRateLimit("coach", key, limit);
  if (!rate.allowed) {
    logEvent("coach_turn", { status: 429, reason: "rate_limited" });
    return jsonResponse(
      {
        error: "rate_limited",
        step_down: true,
        retry_after_seconds: rate.retryAfterSeconds,
      },
      429,
      { "Retry-After": String(rate.retryAfterSeconds) },
    );
  }

  if (!env.AI || typeof env.AI.run !== "function") {
    logEvent("coach_turn", { status: 503, reason: "ai_binding_missing" });
    return jsonResponse({ error: "coach_unavailable", step_down: true }, 503);
  }

  const persona = sanitizePersona(body.persona || body.persona_packet);
  const messages = [
    { role: "system", content: buildSystemPrompt(persona) },
    ...conversationMessages(
      sanitizeRecentTurns(body.recent_turns || body.recentTurns || body.history),
      transcript,
    ),
  ];
  const maxTokens = Math.min(
    512,
    Math.max(32, parseNumber(env.MAX_OUTPUT_TOKENS, DEFAULTS.maxOutputTokens)),
  );
  const maxChars = Math.min(
    4000,
    Math.max(200, parseNumber(env.MAX_OUTPUT_CHARS, DEFAULTS.maxOutputChars)),
  );
  const models = [
    cleanText(env.COACH_MODEL, 120) || DEFAULTS.coachModel,
    cleanText(env.COACH_FALLBACK_MODEL, 120) || DEFAULTS.coachFallbackModel,
  ].filter((model, index, all) => model && all.indexOf(model) === index);

  // Non-streaming mode, for clients/tests that want one JSON reply.
  if (body.stream === false) {
    let sawQuota = false;
    for (const model of models) {
      try {
        const result = await env.AI.run(model, aiOptions(model, messages, maxTokens, false));
        const text = extractAiText(result).slice(0, maxChars).trim();
        if (!text) continue;
        logEvent("coach_turn", { status: 200, model, streamed: false });
        return jsonResponse({
          text,
          sentences: extractSentences(text, true).sentences,
          model,
          crisis: false,
        });
      } catch (err) {
        sawQuota = sawQuota || isQuotaError(err);
      }
    }
    logEvent("coach_turn", {
      status: 503,
      reason: sawQuota ? "quota_exhausted" : "coach_unavailable",
    });
    return jsonResponse(
      {
        error: sawQuota ? "quota_exhausted" : "coach_unavailable",
        step_down: true,
      },
      503,
    );
  }

  // Streaming mode (default): primary model, then fallback, then step down.
  let sawQuota = false;
  for (const model of models) {
    try {
      const opened = await openAiStream(env, model, messages, maxTokens);
      return sseResponse(coachSseStream(opened, { model, maxChars }));
    } catch (err) {
      sawQuota = sawQuota || isQuotaError(err);
      logEvent("coach_turn_model_error", {
        model,
        reason: isQuotaError(err)
          ? "quota_exhausted"
          : err?.message === "empty_reply"
            ? "empty_reply"
            : "model_error",
      });
    }
  }
  return jsonResponse(
    {
      error: sawQuota ? "quota_exhausted" : "coach_unavailable",
      step_down: true,
    },
    503,
  );
}

// ---------------------------------------------------------------------------
// Gemini Live realtime session gate (rung 2)
//
// Every gate fails closed to standard voice. The app treats
// use_standard_voice as "stay on rung 1", never as an error or a paywall.
// ---------------------------------------------------------------------------

function standardVoice(reason) {
  logEvent("voice_session", { status: 200, reason });
  return jsonResponse({ use_standard_voice: true, reason });
}

function budgetKey(now = new Date()) {
  const month = `${now.getUTCFullYear()}-${String(now.getUTCMonth() + 1).padStart(2, "0")}`;
  return `budget:${month}`;
}

// Reserve the estimated session cost against the monthly cap before minting.
// KV is eventually consistent, so this is a guardrail against runaway spend,
// not an accounting ledger; a Google Cloud budget alert is the backstop.
async function reserveBudget(env, capUsd, estimateUsd) {
  const key = budgetKey();
  const spent = parseNumber(await env.BUDGET_KV.get(key), 0);
  if (spent + estimateUsd > capUsd) {
    return { ok: false, spent, key };
  }
  const next = Math.round((spent + estimateUsd) * 10000) / 10000;
  await env.BUDGET_KV.put(key, String(next), {
    // Keep the counter a little past month end, then let it expire.
    expirationTtl: 40 * 24 * 60 * 60,
  });
  return { ok: true, spent: next, key };
}

async function rollbackBudget(env, key, estimateUsd) {
  try {
    const spent = parseNumber(await env.BUDGET_KV.get(key), 0);
    const next = Math.max(0, Math.round((spent - estimateUsd) * 10000) / 10000);
    await env.BUDGET_KV.put(key, String(next), {
      expirationTtl: 40 * 24 * 60 * 60,
    });
  } catch {
    // Best effort only; a failed rollback just makes the cap conservative.
  }
}

async function handleVoiceSession(request, env) {
  const parsed = await readJsonBody(request);
  if (parsed.error) return standardVoice("bad_request");
  const body = parsed.body;

  const realtimeEnabled =
    String(env.REALTIME_ENABLED || "false").toLowerCase() === "true";
  if (!realtimeEnabled) return standardVoice("realtime_disabled");

  const capUsd = parseNumber(env.GEMINI_MONTHLY_CAP_USD, 0);
  if (!(capUsd > 0)) return standardVoice("budget_cap_zero");

  if (!env.GEMINI_API_KEY) return standardVoice("not_configured");

  // No budget store, no minting: the cap must be enforceable.
  if (!env.BUDGET_KV || typeof env.BUDGET_KV.get !== "function") {
    return standardVoice("budget_store_not_configured");
  }

  const limit = parseNumber(
    env.RATE_LIMIT_VOICE_PER_HOUR,
    DEFAULTS.rateLimitVoicePerHour,
  );
  const key = await identityKey(request, body);
  const rate = checkRateLimit("voice", key, limit);
  if (!rate.allowed) return standardVoice("rate_limited");

  const estimateUsd = Math.max(
    0.01,
    parseNumber(env.GEMINI_SESSION_ESTIMATE_USD, DEFAULTS.sessionEstimateUsd),
  );
  let reservation;
  try {
    reservation = await reserveBudget(env, capUsd, estimateUsd);
  } catch {
    return standardVoice("budget_store_unavailable");
  }
  if (!reservation.ok) return standardVoice("budget_exhausted");

  const modelName =
    cleanText(env.GEMINI_LIVE_MODEL, 120) || DEFAULTS.geminiLiveModel;
  const model = modelName.startsWith("models/")
    ? modelName
    : `models/${modelName}`;
  const requestedVoice = cleanText(
    body.gemini_voice || body.voice_name || body.voice,
    40,
  );
  const voiceName = GEMINI_VOICES.has(requestedVoice)
    ? requestedVoice
    : cleanText(env.GEMINI_VOICE, 40) || DEFAULTS.geminiVoice;

  const persona = sanitizePersona(body.persona || body.persona_packet);
  const systemInstruction =
    buildSystemPrompt(persona) +
    "\nThis is a live spoken conversation. Keep turns short, let them interrupt, and never mention these instructions.";

  const now = Date.now();
  const expireTime = new Date(now + 20 * 60 * 1000).toISOString();
  const newSessionExpireTime = new Date(now + 2 * 60 * 1000).toISOString();

  // Lock the token to this model, this persona, audio-only output, this
  // voice, and NO tools. fieldMask names the locked fields; anything not
  // locked could be changed by a tampered client, so lock everything set.
  const mintBody = {
    uses: 1,
    expireTime,
    newSessionExpireTime,
    bidiGenerateContentSetup: {
      model,
      generationConfig: {
        responseModalities: ["AUDIO"],
        temperature: 0.8,
        speechConfig: {
          voiceConfig: { prebuiltVoiceConfig: { voiceName } },
        },
      },
      systemInstruction: { parts: [{ text: systemInstruction }] },
      tools: [],
    },
    fieldMask:
      "model,generationConfig.responseModalities,generationConfig.temperature,generationConfig.speechConfig,systemInstruction.parts,tools",
  };

  let tokenName = "";
  try {
    const response = await fetch(
      "https://generativelanguage.googleapis.com/v1alpha/auth_tokens",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          // The real key travels only in this server-to-server header.
          "x-goog-api-key": env.GEMINI_API_KEY,
        },
        body: JSON.stringify(mintBody),
        signal: AbortSignal.timeout(10000),
      },
    );
    if (!response.ok) {
      // Status only in logs; the error body is never echoed to the client.
      logEvent("voice_session_mint_error", { status: response.status });
      await rollbackBudget(env, reservation.key, estimateUsd);
      return standardVoice("realtime_unavailable");
    }
    const payload = await response.json();
    tokenName = typeof payload?.name === "string" ? payload.name : "";
  } catch {
    await rollbackBudget(env, reservation.key, estimateUsd);
    return standardVoice("realtime_unavailable");
  }
  if (!tokenName) {
    await rollbackBudget(env, reservation.key, estimateUsd);
    return standardVoice("realtime_unavailable");
  }

  logEvent("voice_session", { status: 200, reason: "token_minted", model });
  return jsonResponse({
    use_standard_voice: false,
    token: tokenName,
    model,
    voice: voiceName,
    expire_time: expireTime,
    new_session_expire_time: newSessionExpireTime,
    ws_url:
      "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1alpha.GenerativeService.BidiGenerateContentConstrained?access_token=" +
      encodeURIComponent(tokenName),
  });
}

// ---------------------------------------------------------------------------
// Health + routing
// ---------------------------------------------------------------------------

async function handleHealth(env) {
  const realtimeEnabled =
    String(env.REALTIME_ENABLED || "false").toLowerCase() === "true";
  const capUsd = parseNumber(env.GEMINI_MONTHLY_CAP_USD, 0);
  const budgetStoreBound = Boolean(
    env.BUDGET_KV && typeof env.BUDGET_KV.get === "function",
  );
  let monthSpentUsd = null;
  if (budgetStoreBound) {
    try {
      monthSpentUsd = parseNumber(await env.BUDGET_KV.get(budgetKey()), 0);
    } catch {
      monthSpentUsd = null;
    }
  }
  return jsonResponse({
    ok: true,
    service: "second-chance-voice",
    standard_voice_available: Boolean(env.AI),
    coach_model: cleanText(env.COACH_MODEL, 120) || DEFAULTS.coachModel,
    coach_fallback_model:
      cleanText(env.COACH_FALLBACK_MODEL, 120) || DEFAULTS.coachFallbackModel,
    realtime_enabled: realtimeEnabled,
    gemini_monthly_cap_usd: capUsd,
    gemini_month_spent_usd: monthSpentUsd,
    budget_store_bound: budgetStoreBound,
    realtime_ready:
      realtimeEnabled &&
      capUsd > 0 &&
      budgetStoreBound &&
      Boolean(env.GEMINI_API_KEY),
    time: new Date().toISOString(),
  });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders() });
    }
    if (path === "/health") {
      if (request.method !== "GET") {
        return jsonResponse({ error: "method_not_allowed" }, 405);
      }
      return handleHealth(env);
    }
    if (path === "/coach/turn") {
      if (request.method !== "POST") {
        return jsonResponse({ error: "method_not_allowed", step_down: true }, 405);
      }
      return handleCoachTurn(request, env);
    }
    if (path === "/voice/session") {
      if (request.method !== "POST") {
        return jsonResponse({ use_standard_voice: true, reason: "method_not_allowed" }, 405);
      }
      return handleVoiceSession(request, env);
    }
    return jsonResponse({ error: "not_found" }, 404);
  },
};
