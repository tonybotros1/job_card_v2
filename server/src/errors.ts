/** An error the client is meant to see: HTTP status, stable code, plain message. */
export class HttpError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
  ) {
    super(message);
  }
}

export const Errors = {
  badRequest: (message: string, code = 'BAD_REQUEST') => new HttpError(400, code, message),
  unauthorized: (message = 'Please sign in again', code = 'UNAUTHORIZED') => new HttpError(401, code, message),
  forbidden: (message = 'You are not allowed to do this') => new HttpError(403, 'FORBIDDEN', message),
  notFound: (what = 'Not found') => new HttpError(404, 'NOT_FOUND', what),
  conflict: (message: string, code = 'CONFLICT') => new HttpError(409, code, message),
  tooLarge: (message: string) => new HttpError(413, 'TOO_LARGE', message),
};
