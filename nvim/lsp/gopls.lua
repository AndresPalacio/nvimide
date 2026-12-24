return {
	cmd = { "gopls" },
	filetypes = { "go", "gomod", "gowork" },
	root_markers = { "go.work", "go.mod", ".git" },
	settings = {
		gopls = {
			semanticTokens = true, -- colorea Go sin treesitter
			usePlaceholders = true,
			completeUnimported = true,
			staticcheck = true,
			symbolScope = "workspace",
			analyses = { unusedparams = true, nilness = true, unusedwrite = true },
		},
	},
}
