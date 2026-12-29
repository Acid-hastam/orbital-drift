-- Extra autostart processes.
-- Lock straight into acid.lock after Passwordless Login autologin.
o.exec_on_start(os.getenv("HOME") .. "/.local/bin/lock-on-boot")
