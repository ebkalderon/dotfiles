---@brief
---
--- https://clangd.llvm.org/installation.html
---
--- - NOTE: Clang >= 11 is recommended! See [#23](https://github.com/neovim/nvim-lspconfig/issues/23).
--- - clangd relies on a [JSON compilation database](https://clang.llvm.org/docs/JSONCompilationDatabase.html)
---   named `compile_commands.json`, see https://clangd.llvm.org/installation#compile_commandsjson
--- - If `compile_commands.json` doesn't exist in the project root directory
---   nor in a `build` directory, symlink it to either one of those locations:
---   ```
---   ln -s /path/to/myproject/non_standard/compile_commands.json /path/to/myproject/
---   ```

---@param opts vim.api.keyset.create_user_command.command_args
local function generate_compile_commands(client, opts)
  local root = client.root_dir or vim.fn.getcwd()
  local cmd = { "cmake", "-S", root, "-B", root .. "/build", "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" }

  if opts.args ~= '' then
    vim.list_extend(cmd, { "--preset", opts.args })
  end

  local function on_exit(result)
    vim.schedule(function()
      if result.code == 0 then
        vim.notify("compile_commands.json updated", vim.log.levels.INFO)
        vim.cmd("lsp restart clangd")
      else
        vim.notify("CMake failed:\n" .. result.stderr, vim.log.levels.ERROR)
      end
    end)
  end

  vim.system(cmd, { text = true }, on_exit)
end

-- https://clangd.llvm.org/extensions.html#switch-between-sourceheader
local function switch_source_header(bufnr, client)
  local method_name = "textDocument/switchSourceHeader"

  ---@diagnostic disable-next-line:param-type-mismatch
  if not client or not client:supports_method(method_name) then
    return vim.notify(("method %s is not supported by any servers active on the current buffer"):format(method_name))
  end

  local params = vim.lsp.util.make_text_document_params(bufnr)

  ---@diagnostic disable-next-line:param-type-mismatch
  client:request(method_name, params, function(err, result)
    if err then
      error(tostring(err))
    end
    if not result then
      vim.notify("corresponding file cannot be determined")
      return
    end
    vim.cmd.edit(vim.uri_to_fname(result))
  end, bufnr)
end

local function symbol_info(bufnr, client)
  local method_name = "textDocument/symbolInfo"

  ---@diagnostic disable-next-line:param-type-mismatch
  if not client or not client:supports_method(method_name) then
    return vim.notify("Clangd client not found", vim.log.levels.ERROR)
  end

  local win = vim.api.nvim_get_current_win()
  local params = vim.lsp.util.make_position_params(win, client.offset_encoding)

  ---@diagnostic disable-next-line:param-type-mismatch
  client:request(method_name, params, function(err, res)
    if err or #res == 0 then
      -- Clangd always returns an error, there is no reason to parse it
      return
    end

    local container = string.format("container: %s", res[1].containerName) ---@type string
    local name = string.format("name: %s", res[1].name) ---@type string

    vim.lsp.util.open_floating_preview({ name, container }, "", {
      height = 2,
      width = math.max(string.len(name), string.len(container)),
      focusable = false,
      focus = false,
      title = "Symbol Info",
    })
  end, bufnr)
end

---@class ClangdInitializeResult: lsp.InitializeResult
---@field offsetEncoding? string

---@type vim.lsp.Config
return {
  cmd = { "clangd" },
  filetypes = { "c", "c.doxygen", "cpp", "cpp.doxygen", "objc", "objcpp", "cuda" },
  root_markers = {
    ".clangd",
    ".clang-tidy",
    ".clang-format",
    "compile_commands.json",
    "compile_flags.txt",
    "configure.ac",
    ".git",
  },
  get_language_id = function(_, ftype)
    local t = { objc = "objective-c", objcpp = "objective-cpp", cuda = "cuda-cpp" }
    return t[ftype] or ftype
  end,
  capabilities = {
    textDocument = {
      completion = {
        editsNearCursor = true,
      },
    },
    -- WARNING: Deprecated in `clangd-21`, will go away in `clangd-23`.
    -- https://clangd.llvm.org/extensions.html#utf-8-offsets
    offsetEncoding = { "utf-8", "utf-16" },
  },
  ---@param init_result ClangdInitializeResult
  on_init = function(client, init_result)
    if init_result.offsetEncoding then
      client.offset_encoding = init_result.offsetEncoding
    end
  end,
  on_attach = function(client, bufnr)
    vim.api.nvim_buf_create_user_command(bufnr, "LspClangdCMakeGen", function(opts)
      generate_compile_commands(client, opts)
    end, { desc = "Generate compile_commands.json with CMake", nargs = "?" })

    vim.api.nvim_buf_create_user_command(bufnr, "LspClangdSwitchSourceHeader", function()
      switch_source_header(bufnr, client)
    end, { desc = "Switch between source/header" })

    vim.api.nvim_buf_create_user_command(bufnr, "LspClangdShowSymbolInfo", function()
      symbol_info(bufnr, client)
    end, { desc = "Show symbol info" })
  end,
}
