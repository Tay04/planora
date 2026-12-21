const apiKey = process.env.DEEPSEEK_API_KEY;

if (!apiKey) {
  throw new Error("DEEPSEEK_API_KEY is missing");
}

const response = await fetch(
  "https://api.deepseek.com/v1/tools/search",
  {
    method: "POST",
    headers: {
      Authorization: `Bearer ${apiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      query: "Universal Studios Singapore official adult admission ticket price",
      count: 5,
      need_content: true,
    }),
    signal: AbortSignal.timeout(15000),
  }
);

console.log("HTTP Status:", response.status);

if (!response.ok) {
  throw new Error(`DeepSeek Search failed: ${response.status}`);
}

const data = await response.json();

for (const result of data.results ?? []) {
  console.log({
    title: result.title,
    url: result.url,
    summary: result.summary,
    hasContent: Boolean(result.content),
  });
}