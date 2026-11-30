# Package

version       = "0.1.11"
author        = "George Lemon"
description   = "JavaScript runtime on JavaScriptCore"
license       = "MIT"
srcDir        = "src"
bin           = @["carne"]
binDir        = "bin"


# Dependencies

requires "nim >= 2.2.10"
requires "datpkgr >= 0.1.13"
requires "javascriptcore >= 0.1.0"

requires "nimcypher >= 0.2.5"
requires "openparser >= 0.4.1"
requires "marvdown >= 0.2.7"
requires "mimedb >= 0.1.4"
requires "powpow >= 0.2.4"
requires "archive >= 0.1.0"
requires "semver >= 1.2.3"
requires "db_connector >= 0.1.0"
requires "sweetsyntax >= 0.2.5"
requires "pluginkit >= 0.2.0"
requires "squeezy >= 0.1.1"
