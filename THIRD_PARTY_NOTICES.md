# Third-Party Notices

Original **Orbital Drift** assets and configurations are licensed under the MIT License (see [`LICENSE`](LICENSE)).

Note on third-party assets:

- Upstream Omarchy plugins bundled in `plugins/` are licensed under the MIT License, with their upstream `LICENSE` files preserved in-tree:
  - [`BibekBhusal0/omarchy-better-menu`](https://github.com/BibekBhusal0/omarchy-better-menu) (`bibek.menu`, MIT License — `plugins/bibek.menu/LICENSE`)
  - [`rezar-84/omarchy-input-osd`](https://github.com/rezar-84/omarchy-input-osd) (`com.codazzel.input-osd`, MIT License — `plugins/com.codazzel.input-osd/LICENSE`)
  - [`jfg96/omarchy-nearby`](https://github.com/jfg96/omarchy-nearby) (`oma.nearby`, MIT License — `plugins/oma.nearby/LICENSE`)
- The following 14 `acid.*` plugins are modified clones of Omarchy's built-in plugins ([`omacom/omarchy`](https://github.com/omacom/omarchy), MIT License), each declaring `"clonedFrom": "omarchy.*"` in its `manifest.json`:
  - `acid.audio` (`omarchy.audio`)
  - `acid.clock` (`omarchy.clock`)
  - `acid.dock` (`omarchy.dock`)
  - `acid.elsewhen` (`omarchy.elsewhen`)
  - `acid.keyboard-layout` (`omarchy.keyboard-layout`)
  - `acid.lock` (`omarchy.lock`)
  - `acid.monitor` (`omarchy.monitor`)
  - `acid.network` (`omarchy.network`)
  - `acid.notifications` (`omarchy.notifications`)
  - `acid.osd` (`omarchy.osd`)
  - `acid.system-update` (`omarchy.system-update`)
  - `acid.tray` (`omarchy.tray`)
  - `acid.weather` (`omarchy.weather`)
  - `acid.workspaces` (`omarchy.workspaces`)
- Runtime dependencies: this repository configures and runs on **Hyprland** (BSD 3-Clause) and **Quickshell** (LGPL-3.0) without bundling either runtime's source code.
- Curated wallpapers in `theme/orbital-drift/backgrounds/` remain the property of their respective artists (including selections from the Axenide wallpaper pack).
