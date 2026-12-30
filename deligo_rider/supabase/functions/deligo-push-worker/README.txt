Deploy this single index.ts as Edge Function named exactly deligo-push-worker.
Disable Verify JWT for this function ONLY (custom high-entropy secret header required in handler);
do not disable JWT verification for unrelated functions. Set FIREBASE_SERVICE_ACCOUNT_JSON and
DELIGO_PUSH_WAKE_SECRET in Supabase Edge Function Secrets. Supabase injects server-only keys.
Never place service credentials into this folder, client Dart, public repo, or chat.
