local plugins = {
  {
    src = 'https://www.github.com/olimorris/codecompanion.nvim',
    version = vim.version.range '^19.0.0',
  },
  'https://github.com/nvim-lua/plenary.nvim',
  'https://github.com/nvim-treesitter/nvim-treesitter',
  'https://www.github.com/ravitemer/codecompanion-history.nvim',
}

vim.schedule(function()
  vim.pack.add(plugins)

  -- `opencode` is a built-in ACP adapter in CodeCompanion, so it must be
  -- extended as an ACP adapter (not an `openai_compatible` HTTP one).
  local opencode = require('codecompanion.adapters').extend('opencode', {
    defaults = { model = 'opencode/big-pickle' },
  })

  local gemini = require('codecompanion.adapters').extend('gemini', {
    env = { api_key = os.getenv 'GEMINI_API_KEY' },
    schema = {
      model = { default = 'gemini-3.5-flash' },
      -- Keep auxiliary requests (chat titles/summaries) fast.
      thinkingLevel = { default = 'low' },
    },
  })

  local llama = require('codecompanion.adapters').extend('openai_compatible', {
    env = {
      url = 'http://127.0.0.1:9090', -- replace with your llama.cpp instance
      chat_url = '/v1/chat/completions',
    },
    handlers = {
      parse_message_meta = function(self, data)
        local extra = data.extra
        if extra and extra.reasoning_content then
          data.output.reasoning = { content = extra.reasoning_content }
          if data.output.content == '' then data.output.content = nil end
        end
        return data
      end,
    },
  })

  require('codecompanion').setup {
    adapters = { acp = { opencode = opencode }, http = { gemini = gemini, llama = llama } },
    interactions = {
      chat = {
        adapter = 'opencode',
        slash_commands = {
          ['file'] = { callback = 'strategies.chat.slash_commands.file', opts = { provider = 'telescope', contains_code = true } },
          ['buffer'] = { callback = 'strategies.chat.slash_commands.buffer' },
          ['symbols'] = { callback = 'strategies.chat.slash_commands.symbols' },
        },
      },
      inline = { adapter = 'opencode' },
      agent = { adapter = 'opencode' },
      cmd = { adapter = 'opencode' },
    },
    display = {
      chat = {
        window = { width = 0.40 },
      },
      action_palette = { width = 0.5, height = 0.3 },
    },
    opts = {
      log_level = 'INFO',
      auto_submit = false,
    },
    extensions = {
      history = {
        enabled = true,
        opts = {
          -- History titles/summaries require an HTTP adapter (ACP like `opencode`
          -- isn't supported). Use `gemini` rather than the local `llama` server
          -- on 127.0.0.1:9090, which may not be running.
          title_generation_opts = { adapter = 'gemini', model = 'gemini-3.5-flash' },
          summary = {
            generation_opts = { adapter = 'gemini', model = 'gemini-3.5-flash' },
          },
          auto_save = false,
          chat_filter = function(chat_data) return chat_data.cwd == vim.fn.getcwd() end,
        },
      },
    },
  }

  vim.keymap.set('n', '<leader>ac', '<cmd>CodeCompanionChat Toggle<CR>', { desc = '[A]I [C]hat Toggle' })
  vim.keymap.set('n', '<leader>aa', '<cmd>CodeCompanionActions<CR>', { desc = '[A]I [A]ctions' })
  vim.keymap.set('v', '<leader>ac', '<cmd>CodeCompanionChat<CR>', { desc = '[A]I [C]hat Add' })
  vim.keymap.set('v', '<leader>af', '<cmd>CodeCompanion /fix<CR>', { desc = '[A]I [I]nline Assistant' })
  vim.keymap.set('v', '<leader>ae', '<cmd>CodeCompanion /explain<CR>', { desc = '[A]I [E]xplain/Cmd' })
  vim.keymap.set('n', '<leader>ah', '<cmd>CodeCompanionHistory<CR>', { desc = '[A]I [H]istory' })
end)
