import { handle } from './handler.js';
Deno.serve((request: Request) => handle(request, Deno.env.toObject()));
