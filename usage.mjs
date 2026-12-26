// Standard USD per million text tokens, checked 2026-12-26.
// https://developers.openai.com/api/docs/pricing/
// https://platform.claude.com/docs/en/about-claude/pricing
// Input, output, cached input, short write, long write.
const rates = new Map(Object.entries({
  "claude-opus-5-5":[4,20,.2,5,8], "claude-opus-5-6":[4,20,.2,5,8],
  "claude-sonnet-5-6":[2,10,.1,2.5,4], "claude-haiku-5-5":[.1,.5,.01,.125,.2],
  "claude-fable-5-2":[8,40,.2,10,16],
  "gpt-6.3-astra":[8,40,.4], "gpt-6.2-astra":[8,40,.4],
  "gpt-6.2-sol":[2,10,.1], "gpt-6.1-sol":[2,10,.1],
  "gpt-6.1-terra":[1,5,.05], "gpt-6-luna":[.1,.5,.01],
  "gpt-6-astra":[10,50,1], "gpt-6-sol":[2,10,.2], "gpt-5.6-luna":[.2,1.2,.02],
}));
const count = n => Number.isSafeInteger(n) && n >= 0;

export function measure(engine, model, data) {
  const u = data?.usage;
  const anthropic = engine === "claude" || engine === "anthropic";
  const cached = anthropic ? u?.cache_read_input_tokens ?? 0
    : u?.cached_input_tokens ?? u?.input_tokens_details?.cached_tokens ?? 0;
  const writes = anthropic ? u?.cache_creation_input_tokens ?? 0 : 0;
  const hour = anthropic ? u?.cache_creation?.ephemeral_1h_input_tokens ?? 0 : 0;
  if (![u?.input_tokens,u?.output_tokens,cached,writes,hour].every(count) || hour > writes) return null;
  // OpenAI already includes cache hits in input. Anthropic reports them separately.
  const input = u.input_tokens + (anthropic ? cached + writes : 0);
  const output = u.output_tokens;
  if (input < cached || !count(input + output)) return null;
  const id = (typeof data.model === "string" ? data.model : model ?? "").replace(/-\d{4}-\d{2}-\d{2}$/, "");
  let rate = rates.get(id);
  if (id === "claude-haiku-5-5" && input > 100000) rate = [.5,2.5,.05,.625,1];
  if (!anthropic && input > 272000 && rate) {
    rate = ["gpt-6.3-astra","gpt-6.2-sol","gpt-6.1-terra","gpt-6-luna","gpt-6.2-astra"].includes(id)
      ? [rate[0]*2,rate[1]*1.5,rate[2]*2] : null;
  }
  let usd = null;
  if (engine === "claude" && Number.isFinite(data.total_cost_usd) && data.total_cost_usd >= 0) {
    usd = data.total_cost_usd;
  } else if (rate && anthropic === id.startsWith("claude-")) {
    const [base,out,read,short=0,long=0] = rate;
    usd = ((input-cached-writes)*base + output*out + cached*read + (writes-hour)*short + hour*long)/1e6;
  }
  return {input,output,cached,usd};
}
