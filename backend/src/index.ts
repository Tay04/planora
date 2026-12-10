import { createApp } from './app.js';
import { env } from './config/env.js';

const app = createApp();

app.listen(env.PORT, '0.0.0.0', () => {
  console.log(
    `[Planora BFF] Listening on http://0.0.0.0:${env.PORT} (${env.NODE_ENV}, aiMode=${env.AI_MOCK_MODE ? 'mock' : 'live'})`,
  );
});
