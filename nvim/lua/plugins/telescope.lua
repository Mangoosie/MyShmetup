local function make_grep_previewer(opts)
  opts = opts or {}
  local from_entry = require('telescope.from_entry')
  local Path = require('plenary.path')
  local utils = require('telescope.utils')
  local conf = require('telescope.config').values
  local previewers = require('telescope.previewers')
  local ns = vim.api.nvim_create_namespace('user.grep_preview')
  local cwd = opts.cwd or vim.uv.cwd()

  -- ripgrep flags that consume the following argument as their value
  local flags_with_value = {
    ['-g'] = true, ['--glob'] = true, ['--iglob'] = true,
    ['-t'] = true, ['--type'] = true, ['-T'] = true, ['--type-not'] = true,
    ['--type-add'] = true, ['--type-clear'] = true,
    ['-e'] = true, ['--regexp'] = true,
    ['-f'] = true, ['--file'] = true, ['--ignore-file'] = true,
    ['-m'] = true, ['--max-count'] = true, ['--max-depth'] = true,
    ['--max-filesize'] = true,
    ['-A'] = true, ['--after-context'] = true,
    ['-B'] = true, ['--before-context'] = true,
    ['-C'] = true, ['--context'] = true,
    ['-j'] = true, ['--threads'] = true,
    ['--encoding'] = true, ['--engine'] = true,
    ['--pre'] = true, ['--pre-glob'] = true,
    ['-r'] = true, ['--replace'] = true,
    ['--sort'] = true, ['--sortr'] = true,
    ['--max-columns'] = true,
    ['--path-separator'] = true,
    ['--context-separator'] = true,
    ['--field-context-separator'] = true,
    ['--field-match-separator'] = true,
    ['--color'] = true, ['--colors'] = true,
    ['--hyperlink-format'] = true,
    ['--hostname-bin'] = true,
    ['--dfa-size-limit'] = true, ['--regex-size-limit'] = true,
  }

  local function get_query(status)
    if not (status and status.picker) then
      return nil
    end

    local ok, prompt = pcall(function()
      return status.picker:_get_prompt()
    end)
    if not ok or type(prompt) ~= 'string' or prompt == '' then
      return nil
    end

    -- builtin.live_grep sends the prompt to ripgrep verbatim
    if status.picker.prompt_title ~= 'Live Grep (Args)' then
      return { pattern = prompt, fixed = false }
    end

    -- live_grep_args: parse flags out of the prompt
    local ok_parser, parser = pcall(require, 'telescope-live-grep-args.prompt_parser')
    if not ok_parser then
      return { pattern = prompt, fixed = false }
    end

    local ok_parse, parts = pcall(parser.parse, prompt, true)
    if not ok_parse or type(parts) ~= 'table' then
      return { pattern = prompt, fixed = false }
    end

    local fixed = false
    local case_mode
    local pattern
    local expect_pattern = false
    local skip_next = false

    for _, part in ipairs(parts) do
      if expect_pattern then
        pattern = part
        expect_pattern = false
      elseif skip_next then
        skip_next = false
      elseif part == '-F' or part == '--fixed-strings' then
        fixed = true
      elseif part == '-i' or part == '--ignore-case' then
        case_mode = 'insensitive'
      elseif part == '-s' or part == '--case-sensitive' then
        case_mode = 'sensitive'
      elseif part == '-S' or part == '--smart-case' then
        case_mode = nil
      elseif part == '-e' or part == '--regexp' then
        expect_pattern = true
      elseif part:sub(1, 1) == '-' then
        if flags_with_value[part] then
          skip_next = true
        end
      elseif pattern == nil then
        pattern = part
      end
    end

    return {
      pattern = pattern or prompt,
      fixed = fixed,
      case_mode = case_mode,
    }
  end

  local function build_vim_pattern(query)
    local pattern = query.pattern
    local case_prefix
    if query.case_mode == 'insensitive' then
      case_prefix = '\\c'
    elseif query.case_mode == 'sensitive' then
      case_prefix = '\\C'
    else
      -- approximate ripgrep --smart-case
      case_prefix = pattern:find('%u') and '\\C' or '\\c'
    end

    if query.fixed then
      pattern = '\\V' .. pattern:gsub('\\', '\\\\')
    end

    return case_prefix .. pattern
  end

  -- Returns 0-based start and exclusive end byte columns.
  local function find_match_range(line, col, query)
    if not query or not query.pattern or query.pattern == '' then
      return nil
    end

    local ok, match = pcall(vim.fn.matchstrpos, line, build_vim_pattern(query), col)
    if ok and type(match) == 'table' and match[2] == col and match[3] then
      return col, match[3]
    end

    return nil
  end

  local function find_word_range(line, col)
    local ok, word = pcall(vim.fn.matchstr, line:sub(col + 1), '^\\k\\+')
    if ok and word and #word > 0 then
      return col, col + #word
    end

    return nil
  end

  local function jump_to_match(self, bufnr, entry, query)
    pcall(vim.api.nvim_buf_clear_namespace, bufnr, ns, 0, -1)
    if not (entry.lnum and entry.lnum > 0) then
      return
    end

    local row = entry.lnum - 1
    local col = math.max((entry.col or 1) - 1, 0)
    local lines = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)
    local line = lines[1] or ''
    col = math.min(col, #line)

    local start_col, end_col
    if entry.col and entry.colend then
      start_col = entry.col - 1
      end_col = entry.colend - 1
    elseif entry.col then
      start_col, end_col = find_match_range(line, col, query)
      if not start_col then
        start_col, end_col = find_word_range(line, col)
      end
    end

    if start_col and end_col and end_col > start_col then
      pcall(utils.hl_range, bufnr, ns, 'TelescopePreviewLine',
        { row, start_col }, { row, end_col })
    else
      pcall(utils.hl_range, bufnr, ns, 'TelescopePreviewLine', { row, 0 }, { row, -1 })
    end

    -- This is the part stock Telescope skips: column 0 -> entry.col
    pcall(vim.api.nvim_win_set_cursor, self.state.winid, { entry.lnum, col })
    vim.api.nvim_buf_call(bufnr, function()
      vim.cmd('norm! zz')
    end)
  end

  return previewers.new_buffer_previewer({
    title = 'Grep Preview',
    dyn_title = function(_, entry)
      return Path:new(from_entry.path(entry, false, false)):normalize(cwd)
    end,
    get_buffer_by_name = function(_, entry)
      return from_entry.path(entry, false, false)
    end,
    define_preview = function(self, entry, status)
      local p = from_entry.path(entry, true, false)
      if p == nil or p == '' then
        return
      end
      local query = get_query(status)
      conf.buffer_previewer_maker(p, self.state.bufnr, {
        bufname = self.state.bufname,
        winid = self.state.winid,
        preview = opts.preview,
        file_encoding = opts.file_encoding,
        callback = function(bufnr)
          jump_to_match(self, bufnr, entry, query)
        end,
      })
    end,
  })
end

return {
  'nvim-telescope/telescope.nvim',
  tag = 'v0.2.0',
  dependencies = {
    'nvim-lua/plenary.nvim',
    'nvim-telescope/telescope-live-grep-args.nvim',
  },
  config = function()
    local telescope = require('telescope')

    telescope.setup({
      defaults = {
        layout_strategy = 'vertical',
        layout_config = {
          vertical = {
            width = 0.9,
            height = 0.9,
            preview_height = 0.6,
            preview_cutoff = 0,
          },
        },
        grep_previewer = make_grep_previewer,
      },
    })

    telescope.load_extension('live_grep_args')  -- must come after setup

    local builtin = require('telescope.builtin')
    local live_grep_args_shortcuts = require('telescope-live-grep-args.shortcuts')

    vim.keymap.set('n', '<leader>ff', builtin.find_files, { desc = 'Telescope find files' })
    vim.keymap.set('n', '<leader>fg', builtin.live_grep, { desc = 'Telescope live grep' })
    vim.keymap.set('n', '<leader>fb', builtin.buffers, { desc = 'Telescope buffers' })
    vim.keymap.set('n', '<leader>fh', builtin.help_tags, { desc = 'Telescope help tags' })
    vim.keymap.set('n', '<leader>gc', live_grep_args_shortcuts.grep_word_under_cursor, { desc = 'Grep word under cursor' })
  end,
}
