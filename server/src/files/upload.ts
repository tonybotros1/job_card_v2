import { randomBytes } from 'node:crypto';
import { createWriteStream } from 'node:fs';
import { mkdir, rename, rm } from 'node:fs/promises';
import path from 'node:path';
import { pipeline } from 'node:stream/promises';

import type { FastifyRequest } from 'fastify';

import { config } from '../config.js';
import { Errors } from '../errors.js';

export interface Upload {
  buffer: Buffer;
  /** Text fields sent before the file part. */
  fields: Record<string, string>;
}

function textFields(fields: Record<string, unknown>): Record<string, string> {
  const out: Record<string, string> = {};
  for (const [name, part] of Object.entries(fields)) {
    const one = Array.isArray(part) ? part[0] : part;
    if (one && typeof one === 'object' && 'value' in one && typeof one.value === 'string') out[name] = one.value;
  }
  return out;
}

/** Reads a small upload (photo, signature) fully into memory. */
export async function readUpload(request: FastifyRequest, maxBytes: number): Promise<Upload> {
  const part = await request.file({ limits: { fileSize: maxBytes, files: 1 } });
  if (!part) throw Errors.badRequest('No file was sent', 'NO_FILE');
  let buffer: Buffer;
  try {
    buffer = await part.toBuffer();
  } catch {
    throw Errors.tooLarge('This file is too large');
  }
  if (buffer.length === 0) throw Errors.badRequest('The file is empty', 'NO_FILE');
  return { buffer, fields: textFields(part.fields) };
}

/** Streams a large upload (video) straight to its place in the files folder. */
export async function streamUploadTo(request: FastifyRequest, relative: string, maxBytes: number): Promise<void> {
  const part = await request.file({ limits: { fileSize: maxBytes, files: 1 } });
  if (!part) throw Errors.badRequest('No file was sent', 'NO_FILE');
  const target = path.resolve(config.filesDir, relative);
  await mkdir(path.dirname(target), { recursive: true });
  const temporary = `${target}.${randomBytes(4).toString('hex')}.tmp`;
  try {
    await pipeline(part.file, createWriteStream(temporary));
    if (part.file.truncated) throw Errors.tooLarge('This video is too large');
    await rename(temporary, target);
  } catch (error) {
    await rm(temporary, { force: true });
    throw error;
  }
}
