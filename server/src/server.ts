import path from 'node:path';

import cors from '@fastify/cors';
import multipart from '@fastify/multipart';
import rateLimit from '@fastify/rate-limit';
import fastifyStatic from '@fastify/static';
import websocket from '@fastify/websocket';
import Fastify, { type FastifyInstance } from 'fastify';
import { ZodError } from 'zod';

import { adminRoutes } from './admin/routes.js';
import { authRoutes } from './auth/routes.js';
import { verifyAccessToken } from './auth/tokens.js';
import { cardRoutes } from './cards/routes.js';
import { config } from './config.js';
import { HttpError } from './errors.js';
import { hub } from './realtime/hub.js';

export async function buildServer(): Promise<FastifyInstance> {
  const app = Fastify({
    // Requests are not logged one by one; warnings and errors are.
    logger: { level: 'warn' },
    // Behind the reverse proxy: take the caller's address from its headers.
    trustProxy: true,
    bodyLimit: 1024 * 1024,
  });

  app.setErrorHandler((error: unknown, request, reply) => {
    if (error instanceof HttpError) {
      return reply.code(error.status).send({ error: { code: error.code, message: error.message } });
    }
    if (error instanceof ZodError) {
      const first = error.issues[0];
      const where = first?.path.join('.') ?? '';
      return reply.code(400).send({
        error: { code: 'BAD_REQUEST', message: where ? `${where}: ${first?.message}` : (first?.message ?? 'Invalid request') },
      });
    }
    const status = typeof error === 'object' && error && 'statusCode' in error ? Number(error.statusCode) : 500;
    if (status >= 400 && status < 500) {
      const message = error instanceof Error ? error.message : 'Invalid request';
      return reply.code(status).send({ error: { code: status === 429 ? 'TOO_MANY_REQUESTS' : 'BAD_REQUEST', message } });
    }
    request.log.error(error);
    return reply.code(500).send({ error: { code: 'SERVER_ERROR', message: 'Something went wrong on the server' } });
  });

  if (!config.isProduction) {
    // In production the apps and the API share one address, so no CORS is needed.
    await app.register(cors, { origin: true });
    await app.register(fastifyStatic, {
      root: path.resolve(config.filesDir),
      prefix: '/files/',
      immutable: true,
      maxAge: '365d',
    });
  }
  await app.register(rateLimit, { max: 1200, timeWindow: '1 minute' });
  await app.register(multipart);
  await app.register(websocket);

  app.get('/health', async () => ({ ok: true, clients: hub.size }));

  await app.register(
    async (api) => {
      api.get('/health', async () => ({ ok: true }));
      await api.register(authRoutes);
      await api.register(cardRoutes);
      await api.register(adminRoutes);

      /** Live updates. The access token travels in the query, as browsers cannot set headers here. */
      api.get('/ws', { websocket: true }, async (socket, request) => {
        try {
          const { token } = request.query as { token?: string };
          hub.add(socket, await verifyAccessToken(token ?? ''));
          socket.send(JSON.stringify({ type: 'hello' }));
        } catch {
          socket.close(4401, 'unauthorized');
        }
      });
    },
    { prefix: '/api' },
  );

  return app;
}
