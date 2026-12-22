import { withSupabase } from 'npm:@supabase/server@1.10.0'
import { askGroq, AssistantError, readTurns } from './logic.ts'

const DAILY_LIMIT = Number(Deno.env.get('AI_DAILY_LIMIT') ?? 40)
const MODEL = Deno.env.get('GROQ_MODEL') ?? 'openai/gpt-oss-120b'

export default {
  fetch: withSupabase({ auth: 'user' }, async (req, ctx) => {
    try {
      const apiKey = Deno.env.get('GROQ_API_KEY')
      if (!apiKey) throw new AssistantError(503, 'ai_not_set_up')
      const turns = readTurns(await req.json().catch(() => null))

      const allowed = await ctx.supabaseAdmin.rpc('count_ai_use', {
        p_user: ctx.userClaims!.id,
        p_limit: DAILY_LIMIT,
      })
      if (allowed.error) throw allowed.error
      if (!allowed.data) throw new AssistantError(429, 'daily_limit')

      // ctx.supabase follows the access rules, so this is only the caller's data.
      const [items, collections] = await Promise.all([
        ctx.supabase
          .from('resources')
          .select('id,title,url,source,type,notes,tags,collection_id,is_favorite,created_at')
          .order('created_at', { ascending: false })
          .limit(1000),
        ctx.supabase.from('collections').select('id,name').order('created_at').limit(100),
      ])
      if (items.error) throw items.error
      if (collections.error) throw collections.error

      return Response.json(
        await askGroq({
          apiKey,
          model: MODEL,
          turns,
          items: items.data,
          collections: collections.data,
          today: new Date().toISOString().slice(0, 10),
        }),
      )
    } catch (error) {
      if (error instanceof AssistantError) {
        return Response.json({ error: error.message }, { status: error.status })
      }
      console.error(error)
      return Response.json({ error: 'server_error' }, { status: 500 })
    }
  }),
}
