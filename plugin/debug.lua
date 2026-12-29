-- debug.lua
--
-- Shows how to use the DAP plugin to debug your code.
--
-- Primarily focused on configuring the debugger for Go, but can
-- be extended to other languages as well. That's why it's called
-- kickstart.nvim and not kitchen-sink.nvim ;)

local function gh(repo) return 'https://github.com/' .. repo end

vim.pack.add {
  'https://github.com/mfussenegger/nvim-dap',
  { src = 'https://github.com/igorlfs/nvim-dap-view', version = vim.version.range '1.*' },
  gh 'LiadOz/nvim-dap-repl-highlights',
  gh 'mason-org/mason.nvim',
  gh 'jay-babu/mason-nvim-dap.nvim',
}

-- Basic debugging keymaps, feel free to change to your liking!
vim.keymap.set('n', '<leader>da', function() require('dap').continue() end, { desc = 'Debug: Start/Continue' })
vim.keymap.set('n', '<leader>di', function() require('dap').step_into() end, { desc = '[D]ebug: Step [I]nto' })
vim.keymap.set('n', '<leader>do', function() require('dap').step_over() end, { desc = '[D]ebug: Step [O]ver' })
vim.keymap.set('n', '<leader>dO', function() require('dap').step_out() end, { desc = '[D]ebug: Step [O]ut' })
vim.keymap.set('n', '<leader>db', function() require('dap').toggle_breakpoint() end, { desc = 'Debug: Toggle Breakpoint' })
vim.keymap.set('n', '<leader>dB', function()
  local dap = require 'dap'

  -- Search for an existing breakpoint on this line in this buffer
  ---@return dap.SourceBreakpoint bp that was either found, or an empty placeholder
  local function find_bp()
    local buf_bps = require('dap.breakpoints').get(vim.fn.bufnr())[vim.fn.bufnr()]
    ---@type dap.SourceBreakpoint
    for _, candidate in ipairs(buf_bps) do
      if candidate.line and candidate.line == vim.fn.line '.' then return candidate end
    end

    return { condition = '', logMessage = '', hitCondition = '', line = vim.fn.line '.' }
  end

  -- Elicit customization via a UI prompt
  ---@param bp dap.SourceBreakpoint a breakpoint
  local function customize_bp(bp)
    local props = {
      ['Condition'] = {
        value = bp.condition,
        setter = function(v) bp.condition = v end,
      },
      ['Hit Condition'] = {
        value = bp.hitCondition,
        setter = function(v) bp.hitCondition = v end,
      },
      ['Log Message'] = {
        value = bp.logMessage,
        setter = function(v) bp.logMessage = v end,
      },
    }
    local menu_options = {}
    for k, _ in pairs(props) do
      table.insert(menu_options, k)
    end
    vim.ui.select(menu_options, {
      prompt = 'Edit Breakpoint',
      format_item = function(item) return ('%s: %s'):format(item, props[item].value) end,
    }, function(choice)
      if choice == nil then
        -- User cancelled the selection
        return
      end
      props[choice].setter(vim.fn.input {
        prompt = ('[%s] '):format(choice),
        default = props[choice].value,
      })

      -- Set breakpoint for current line, with customizations (see h:dap.set_breakpoint())
      dap.set_breakpoint(bp.condition, bp.hitCondition, bp.logMessage)
    end)
  end

  customize_bp(find_bp())
end, { desc = 'Debug: Set Breakpoint' })
vim.keymap.set({ 'n', 'v' }, '<leader>K', function() require('dap-view').hover() end, { desc = 'Debug: Hover the value' })
vim.keymap.set({ 'n', 'v' }, '<leader>dw', function() require('dap-view').add_expr() end, { desc = 'Debug: Hover the value' })
-- Toggle to see last session result. Without this, you can't see session output in case of unhandled exception.
vim.keymap.set('n', '<leader>du', function() require('dap-view').open() end, { desc = 'Debug: See last session result.' })

local dap = require 'dap'

-- "Debug mode": temporarily map single normal-mode keys to DAP actions while a session is active.
-- See https://igorlfs.github.io/nvim-dap-view/debug-mode
local debug_mode_keys = {
  { 'o', dap.step_over, '[D]ebug: Step [O]ver' },
  { 'i', dap.step_into, '[D]ebug: Step [I]nto' },
  { 'q', dap.step_out, '[D]ebug: Step [O]ut' },
  { 'c', dap.continue, '[D]ebug: [C]ontinue', nowait = true },
  { 'C', dap.run_to_cursor, '[D]ebug: Run to [C]ursor' },
}

local function enable_debug_mode()
  for _, key in ipairs(debug_mode_keys) do
    vim.keymap.set('n', key[1], key[2], { nowait = key.nowait, desc = key[3] })
  end
end

local function disable_debug_mode()
  for _, key in ipairs(debug_mode_keys) do
    vim.keymap.del('n', key[1])
  end
end

dap.listeners.before.initialize['debug-mode-config'] = function()
  if vim.tbl_count(dap.sessions()) == 1 then enable_debug_mode() end
end

for _, event in ipairs { 'event_terminated', 'disconnect' } do
  dap.listeners.before[event]['debug-mode-config'] = function()
    if vim.tbl_count(dap.sessions()) == 1 then disable_debug_mode() end
  end
end

require('mason-nvim-dap').setup {
  -- Makes a best effort to setup the various debuggers with
  -- reasonable debug configurations
  automatic_installation = true,

  -- You can provide additional configuration to the handlers,
  -- see mason-nvim-dap README for more information
  handlers = {},

  -- You'll need to check that you have the required things installed
  -- online, please don't ask me how to install them :)
  ensure_installed = {
    -- Update this to ensure that you have the debuggers for the langs you want
    'js-debug-adapter',
  },
}

require('dap-view').setup {
  winbar = {
    default_section = 'repl',
  },
  virtual_text = {
    enabled = true,
  },
  auto_toggle = true,
}

require('nvim-dap-repl-highlights').setup()
require('nvim-treesitter').install { 'dap_repl' }

local exts = {
  'javascript',
  'typescript',
  'javascriptreact',
  'typescriptreact',
  'vue',
  'svelte',
}

-- Allocate a free IPv4 port and start js-debug-adapter bound to that exact host,
-- so nvim-dap's 127.0.0.1 connection never hits an IPv6 (::1) / IPv4 (127.0.0.1) mismatch.
local function js_debug_adapter(callback)
  local uv = vim.uv or vim.loop
  local tcp = assert(uv.new_tcp(), 'Could not create TCP socket')
  tcp:bind('127.0.0.1', 0)
  local port = tcp:getsockname().port
  tcp:shutdown()
  tcp:close()

  callback {
    type = 'server',
    host = '127.0.0.1',
    port = port,
    executable = {
      command = 'js-debug-adapter',
      args = { tostring(port), '127.0.0.1' },
    },
  }
end

dap.adapters['pwa-node'] = js_debug_adapter

dap.adapters['debugpy'] = {
  type = 'executable',
  command = 'debugpy',
}

dap.adapters['pwa-chrome'] = js_debug_adapter

dap.adapters.nlua = function(callback, config) callback { type = 'server', host = config.host or '127.0.0.1', port = config.port or 8086 } end

dap.configurations.lua = {
  {
    type = 'nlua',
    request = 'attach',
    name = 'Attach to running neovim instance',
  },
}

dap.configurations.python = {
  {
    type = 'python',
    request = 'launch',
    name = 'Launch file',
    program = '${file}',
    cwd = vim.fn.getcwd(),
  },
  {
    type = 'python',
    request = 'attach',
    name = 'Attach to bootdev-server',
    processId = require('dap.utils').pick_process,
    -- connect = function()
    --   local port = tonumber(vim.fn.input 'Port [8765]: ') or 8765
    --   return { port = port }
    -- end,
  },
}

for _, ext in ipairs(exts) do
  dap.configurations[ext] = {
    {
      type = 'pwa-node',
      request = 'launch',
      name = 'Launch Current File (pwa-node)',
      program = '${file}',
      cwd = vim.fn.getcwd(),
      sourceMaps = true,
      outFiles = { '${workspaceFolder}/**/*.js', '!**/node_modules/**' },
      protocol = 'inspector',
      repl_lang = 'javascript',
      console = 'integratedTerminal',
      resolveSourceMapLocations = {
        '${workspaceFolder}/**',
        '!**/node_modules/**',
      },
      skipFiles = { '<node_internals>/**', 'node_modules/**' },
    },
    {
      type = 'pwa-node',
      request = 'launch',
      name = 'Launch Node/Express Program',
      program = function() return vim.fn.input('Path to entry file: ', vim.fn.getcwd() .. '/', 'file') end,
      cwd = '${workspaceFolder}',
      sourceMaps = true,
      outFiles = { '${workspaceFolder}/**/*.js', '!**/node_modules/**' },
      protocol = 'inspector',
      console = 'integratedTerminal',
      resolveSourceMapLocations = {
        '${workspaceFolder}/**',
        '!**/node_modules/**',
      },
      skipFiles = { '<node_internals>/**', 'node_modules/**' },
    },
    {
      type = 'pwa-node',
      request = 'launch',
      name = 'Launch via npm script',
      runtimeExecutable = 'npm',
      runtimeArgs = function()
        local script = vim.fn.input('npm script: ', 'dev')
        return { 'run', script }
      end,
      cwd = '${workspaceFolder}',
      console = 'integratedTerminal',
      sourceMaps = true,
      outFiles = { '${workspaceFolder}/**/*.js', '!**/node_modules/**' },
      autoAttachChildProcesses = true, -- useful for nodemon/tsx watchers
      resolveSourceMapLocations = {
        '${workspaceFolder}/**',
        '!**/node_modules/**',
      },
      skipFiles = { '<node_internals>/**', 'node_modules/**' },
    },
    {
      type = 'pwa-node',
      request = 'attach',
      name = 'Attach to Node Process',
      processId = require('dap.utils').pick_process,
      cwd = '${workspaceFolder}',
      sourceMaps = true,
      outFiles = { '${workspaceFolder}/**/*.js', '!**/node_modules/**' },
      resolveSourceMapLocations = {
        '${workspaceFolder}/**',
        '!**/node_modules/**',
      },
      skipFiles = { '<node_internals>/**', 'node_modules/**' },
    },
    {
      type = 'pwa-node',
      request = 'attach',
      name = 'Attach to Node Port',
      port = function() return tonumber(vim.fn.input 'Debug port [9229]: ') or 9229 end,
      address = 'localhost',
      cwd = '${workspaceFolder}',
      sourceMaps = true,
      outFiles = { '${workspaceFolder}/**/*.js', '!**/node_modules/**' },
      restart = true,
      resolveSourceMapLocations = {
        '${workspaceFolder}/**',
        '!**/node_modules/**',
      },
      skipFiles = { '<node_internals>/**', 'node_modules/**' },
    },
  }
end

-- Change breakpoint icons
vim.api.nvim_set_hl(0, 'DapBreak', { fg = '#e51400' })
vim.api.nvim_set_hl(0, 'DapStop', { fg = '#ffcc00' })
local breakpoint_icons = vim.g.have_nerd_font
    and { Breakpoint = '', BreakpointCondition = '', BreakpointRejected = '', LogPoint = '', Stopped = '' }
  or { Breakpoint = '●', BreakpointCondition = '⊜', BreakpointRejected = '⊘', LogPoint = '◆', Stopped = '⭔' }
for type, icon in pairs(breakpoint_icons) do
  local tp = 'Dap' .. type
  local hl = (type == 'Stopped') and 'DapStop' or 'DapBreak'
  vim.fn.sign_define(tp, { text = icon, texthl = hl, numhl = hl })
end

-- -- Map K to hover during debugging
-- local api = vim.api
-- local keymap_restore = {}
--
-- local function save_and_replace_keymaps()
--   for _, buf in pairs(api.nvim_list_bufs()) do
--     -- Only process valid, loaded buffers
--     if not api.nvim_buf_is_valid(buf) or not api.nvim_buf_is_loaded(buf) then goto continue end
--
--     -- Check if buffer's filetype matches our extensions
--     local ft = api.nvim_buf_get_option(buf, 'filetype')
--     local is_target_ft = false
--     for _, ext in ipairs(exts) do
--       if ft == ext then
--         is_target_ft = true
--         break
--       end
--     end
--
--     if not is_target_ft then goto continue end
--
--     -- Save existing K mapping for this buffer
--     local keymaps = api.nvim_buf_get_keymap(buf, 'n')
--     for _, keymap in pairs(keymaps) do
--       if keymap.lhs == 'K' then
--         keymap_restore[buf] = keymap
--         api.nvim_buf_del_keymap(buf, 'n', 'K')
--         break
--       end
--     end
--
--     ::continue::
--   end
--
--   -- Set debug mapping globally
--   api.nvim_set_keymap('n', 'K', '<Cmd>lua require("dap.ui.widgets").hover()<CR>', { silent = true })
-- end
--
-- local function restore_keymaps()
--   for buf, keymap in pairs(keymap_restore) do
--     if api.nvim_buf_is_valid(buf) and api.nvim_buf_is_loaded(buf) then
--       if keymap.rhs then
--         api.nvim_buf_set_keymap(buf, keymap.mode, keymap.lhs, keymap.rhs, { silent = true })
--       elseif keymap.callback then
--         vim.keymap.set(keymap.mode, keymap.lhs, keymap.callback, { buffer = buf, silent = true })
--       end
--     end
--   end
--   keymap_restore = {}
-- end
--
-- dap.listeners.after['event_stopped']['hover_keymap'] = save_and_replace_keymaps
--
-- dap.listeners.before.event_continued['hover_keymap'] = restore_keymaps
--
-- dap.listeners.before.event_terminated['hover_keymap'] = restore_keymaps
--
