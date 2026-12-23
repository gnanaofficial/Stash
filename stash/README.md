# Stash

Save links from any app. Stash checks them, files them and finds them again.

    flutter run --dart-define-from-file=env.json

Without keys in `env.json` the app runs offline only.

## Connect Supabase and Groq

1. **App keys.** From *Settings > API keys* copy the project URL and the
   **publishable** key (`sb_publishable_...`) into `env.json`. Never put a secret
   key there: the app refuses it, because anything in an app can be extracted.
2. **Database.** Run `node supabase/setup.mjs` and paste the *Session pooler*
   connection string when asked. It creates the tables once and never deletes data.
3. **Groq key.** Under *Edge Functions > Secrets* add `GROQ_API_KEY`.
   Optional: `GROQ_MODEL` (default `openai/gpt-oss-120b`) and `AI_DAILY_LIMIT`
   (questions per person per day, default 40).
4. **Assistant function.** From this folder:

       npx supabase@latest login
       npx supabase@latest functions deploy assistant --remote=YOUR_PROJECT_REF --use-api

5. **Sign-up emails.** Supabase's own mailer only reaches members of your
   Supabase team, two emails an hour. Either turn off *Confirm email* under
   *Authentication > Sign In / Providers > Email* while testing, or add your own
   SMTP service under *Authentication > Emails*, which a public app needs.
   Under *Authentication > URL Configuration* add the redirect URL
   `com.stash.stash://login-callback` so emailed links open the app.

6. **Admins.** They sign up in the app first. Then run
   `node supabase/setup.mjs admins first@x.com second@y.com` (the full list every
   time) and `node supabase/setup.mjs code` to set the secret code. An admin's
   change applies when every admin accepts it or somebody enters the code.

`env.json` is ignored by git.

## Checks

    flutter analyze
    flutter test
    node --experimental-strip-types --test supabase/functions/assistant/logic_test.mjs
