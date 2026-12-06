## GDPackage (gdsh package)

The `gdpackage` commands from [GDPackage](https://github.com/brohd11/godot-gdpackage), packaged for
[gdsh](https://github.com/brohd11/godot-gdsh-cli): the gdsh CLI, Editor Console and MCP. The exporter
comes bundled (godot-gdpackage-export), without GDPackage's editor UI.

```sh
gdsh package install gdpackage
gdsh gdpackage export --release addons/my_plugin
```

Works from the CLI: `install`, `require`, `ci`, `export --release`, `init`, `min_version`.
Needs the plugin in the editor: `open gui`, a plain (non-release) `export`, and the dialog flows of
`new_plugin`. Pick one install: if you have both, this package's `gdpackage` command replaces the
plugin's.
