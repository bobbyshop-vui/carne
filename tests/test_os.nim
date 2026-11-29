from std/os import `/`, createDir, dirExists, fileExists, getTempDir,
  pcDir, removeDir, removeFile, walkDir
import unittest

import carne
import carne/modules
from carne/std/os import install
## Both std/os (above) and carne/std/os bind the name `os`: never
## qualify with bare `os` in this file, use `install` unqualified.

registerStd("std/os", install)

proc tmpPath(name: string): string =
  getTempDir() / ("carne_test_" & name)

proc rmTree(d: string) =
  for k, p in walkDir(d):
    if k == pcDir:
      rmTree(p)
    else:
      removeFile(p)
  removeDir(d)

test "os write/read roundtrip":
  let p = tmpPath("rw.txt")
  defer: removeFile(p)
  discard runCode("require('std/os').writeFile('" & p & "', 'abc123')")
  check runCode("require('std/os').readFile('" & p & "')") == "abc123"

test "os writeFileBytes roundtrips binary":
  let p = tmpPath("wbytes.bin")
  defer: removeFile(p)
  check runCode(
    "const os = require('std/os'); " &
    "const src = new Uint8Array(256); " &
    "for (let i = 0; i < 256; i++) src[i] = i; " &
    "os.writeFileBytes('" & p & "', src); " &
    "const back = os.readFileBytes('" & p & "'); " &
    "back.length + ',' + back[0] + ',' + back[128] + ',' + back[255]") ==
    "256,0,128,255"
  check runCode(
    "const os = require('std/os'); " &
    "os.writeFileBytes('" & p & "', 'hi'); " &
    "os.readFile('" & p & "')") == "hi"
  expect CarneError:
    discard runCode(
      "require('std/os').writeFileBytes('/no/such_dir_xyz/f.bin', 'x')")
  expect CarneError:
    discard runCode("require('std/os').writeFileBytes('x', 42)")

test "os appendFile appends":
  let p = tmpPath("append.txt")
  defer: removeFile(p)
  discard runCode("require('std/os').writeFile('" & p & "', 'ab')")
  discard runCode("require('std/os').appendFile('" & p & "', 'cd')")
  check runCode("require('std/os').readFile('" & p & "')") == "abcd"

test "os read missing throws":
  expect CarneError:
    discard runCode("require('std/os').readFile('/no/such/carne_file_xyz')")

test "os readFile maps large files identically":
  let p = tmpPath("big.txt")
  defer: removeFile(p)
  var want = newString(200 * 1024)
  for i in 0 ..< want.len:
    want[i] = char(ord('a') + (i mod 26))
  writeFile(p, want)
  check runCode("require('std/os').readFile('" & p & "').length") ==
    $want.len
  check runCode(
    "const s = require('std/os').readFile('" & p & "'); " &
    "s.slice(0, 3) + ':' + s.slice(-3)") == "abc:vwx"

test "os readFile empty file":
  let p = tmpPath("empty.txt")
  defer: removeFile(p)
  writeFile(p, "")
  check runCode("require('std/os').readFile('" & p & "')") == ""

test "os readFileBytes returns a Uint8Array":
  let p = tmpPath("bytes.txt")
  defer: removeFile(p)
  writeFile(p, "hi")
  check runCode(
    "require('std/os').readFileBytes('" & p & "') instanceof Uint8Array") ==
    "true"
  check runCode(
    "JSON.stringify(Array.from(require('std/os').readFileBytes('" &
    p & "')))") == "[104,105]"

test "os readFileBytes maps large files without copying":
  let p = tmpPath("big.bin")
  defer: removeFile(p)
  var want = newString(200 * 1024)
  var sum = 0
  for i in 0 ..< want.len:
    want[i] = char(i mod 251)
    sum += i mod 251
  writeFile(p, want)
  check runCode(
    "require('std/os').readFileBytes('" & p & "').length") == $want.len
  check runCode(
    "const b = require('std/os').readFileBytes('" & p & "'); " &
    "let s = 0; for (let i = 0; i < b.length; i++) s += b[i]; s") == $sum
  check runCode(
    "const b = require('std/os').readFileBytes('" & p & "'); " &
    "b[0] + ',' + b[1] + ',' + b[b.length - 1]") ==
    $(0 mod 251) & "," & $(1 mod 251) & "," & $((want.len - 1) mod 251)

test "os readFileBytes preserves all byte values":
  let p = tmpPath("allbytes.bin")
  defer: removeFile(p)
  var want = newString(256)
  for i in 0 ..< 256:
    want[i] = char(i)
  writeFile(p, want)
  check runCode(
    "const b = require('std/os').readFileBytes('" & p & "'); " &
    "b.length + ',' + b[0] + ',' + b[128] + ',' + b[255]") ==
    "256,0,128,255"

test "os readFileBytes empty file is empty":
  let p = tmpPath("empty.bin")
  defer: removeFile(p)
  writeFile(p, "")
  check runCode(
    "const b = require('std/os').readFileBytes('" & p & "'); " &
    "(b instanceof Uint8Array) && b.length") == "0"

test "os readFileBytes missing throws":
  expect CarneError:
    discard runCode(
      "require('std/os').readFileBytes('/no/such/carne_file_xyz')")

test "os exists, isFile and isDir":
  let p = tmpPath("ex.txt")
  defer: removeFile(p)
  check runCode("require('std/os').exists('" & p & "')") == "false"
  check runCode("require('std/os').isFile('" & p & "')") == "false"
  writeFile(p, "x")
  check runCode("require('std/os').exists('" & p & "')") == "true"
  check runCode("require('std/os').isFile('" & p & "')") == "true"
  check runCode("require('std/os').isDir('" & p & "')") == "false"
  check runCode("require('std/os').exists('" & getTempDir() & "')") == "true"
  check runCode("require('std/os').isDir('" & getTempDir() & "')") == "true"
  check runCode("require('std/os').isFile('" & getTempDir() & "')") == "false"

test "os readDir lists name and kind objects":
  let d = tmpPath("dir")
  createDir(d)
  defer: removeDir(d)
  writeFile(d / "a.txt", "a")
  createDir(d / "sub")
  defer: removeDir(d / "sub")
  check runCode(
    "JSON.stringify(require('std/os').readDir('" & d & "')" &
    ".sort((x, y) => x.name < y.name ? -1 : 1))") ==
    """[{"name":"a.txt","kind":"file"},{"name":"sub","kind":"dir"}]"""

test "os readDir missing throws":
  expect CarneError:
    discard runCode("require('std/os').readDir('/no/such/carne_dir_xyz')")

test "os mkdir and remove":
  let d = tmpPath("mkdir")
  defer: removeDir(d)
  discard runCode("require('std/os').mkdir('" & d & "')")
  check dirExists(d)
  let f = d / "gone.txt"
  writeFile(f, "x")
  discard runCode("require('std/os').remove('" & f & "')")
  check not fileExists(f)

test "os mkdir recursive creates parents":
  let d = tmpPath("deep") / "a" / "b"
  defer: rmTree(tmpPath("deep"))
  discard runCode("require('std/os').mkdir('" & d & "', true)")
  check dirExists(d)

test "os removeDir recursive deletes trees":
  let d = tmpPath("tree")
  createDir(d)
  writeFile(d / "f.txt", "x")
  createDir(d / "sub")
  writeFile(d / "sub" / "g.txt", "y")
  discard runCode("require('std/os').removeDir('" & d & "', true)")
  check not dirExists(d)

test "os copy and move roundtrip":
  let src = tmpPath("cp_src.txt")
  let dst = tmpPath("cp_dst.txt")
  let moved = tmpPath("cp_moved.txt")
  defer: removeFile(dst)
  defer: removeFile(moved)
  writeFile(src, "payload")
  defer: removeFile(src)
  discard runCode(
    "require('std/os').copy('" & src & "', '" & dst & "')")
  check readFile(dst) == "payload"
  discard runCode(
    "require('std/os').move('" & dst & "', '" & moved & "')")
  check readFile(moved) == "payload"
  check not fileExists(dst)

test "os symlink roundtrip":
  let target = tmpPath("link_target.txt")
  let link = tmpPath("link_alias.txt")
  defer: removeFile(target)
  defer: removeFile(link)
  writeFile(target, "payload")
  discard runCode(
    "require('std/os').symlink('" & target & "', '" & link & "')")
  check runCode("require('std/os').isSymlink('" & link & "')") == "true"
  check runCode("require('std/os').isSymlink('" & target & "')") == "false"
  check runCode("require('std/os').readLink('" & link & "')") == target
  check runCode("require('std/os').readFile('" & link & "')") == "payload"
  expect CarneError:
    discard runCode("require('std/os').readLink('" & target & "')")

test "os stat reports size, kind and times":
  let p = tmpPath("stat.txt")
  defer: removeFile(p)
  writeFile(p, "12345")
  check runCode(
    "require('std/os').stat('" & p & "').size") == "5"
  check runCode(
    "require('std/os').stat('" & p & "').kind") == "file"
  check runCode(
    "require('std/os').stat('" & getTempDir() & "').kind") == "dir"
  check runCode(
    "const s = require('std/os').stat('" & p & "'); " &
    "s.mtimeMs > 0 && s.atimeMs > 0") == "true"

test "os chmod sets mode and stat reports it":
  let p = tmpPath("chmod.txt")
  defer: removeFile(p)
  writeFile(p, "hi")
  discard runCode(
    "require('std/os').chmod('" & p & "', 420)")
  check runCode(
    "require('std/os').stat('" & p & "').mode") == "420"
  discard runCode(
    "require('std/os').chmod('" & p & "', 384)")
  check runCode(
    "require('std/os').stat('" & p & "').mode") == "384"
  expect CarneError:
    discard runCode("require('std/os').chmod('" & p & "', 512)")
  expect CarneError:
    discard runCode(
      "require('std/os').chmod('/no/such/carne_file_xyz', 420)")

test "os stat missing throws":
  expect CarneError:
    discard runCode("require('std/os').stat('/no/such/carne_file_xyz')")

test "os dir helpers return non-empty paths":
  check runCode("require('std/os').tmpdir().length > 0") == "true"
  check runCode("require('std/os').homedir().length > 0") == "true"
  check runCode("require('std/os').configDir().length > 0") == "true"
  check runCode("require('std/os').cacheDir().length > 0") == "true"

test "os pid is positive":
  check runCode("require('std/os').pid() > 0") == "true"

test "os cpuCount is at least one":
  check runCode("require('std/os').cpuCount() >= 1") == "true"
  check runCode(
    "Number.isInteger(require('std/os').cpuCount())") == "true"

test "os platform and arch match the addon tags":
  check runCode(
    "['macos','linux'].includes(require('std/os').platform())") == "true"
  check runCode(
    "['arm64','x86_64'].includes(require('std/os').arch())") == "true"

test "os exec captures code and output":
  check runCode(
    "JSON.stringify(require('std/os').exec('echo hi').output.trim())") ==
    "\"hi\""
  check runCode("require('std/os').exec('echo hi').code") == "0"
  check runCode("require('std/os').exec('exit 3').code") == "3"

test "os spawn resolves code, stdout and stderr":
  check runCode("(async () => { " &
    "const r = await require('std/os').spawn('echo hi'); " &
    "return r.code + ':' + JSON.stringify(r.stdout) + ':' + " &
    "JSON.stringify(r.stderr); })()") == "0:\"hi\\n\":\"\""
  check runCode("(async () => { " &
    "const r = await require('std/os').spawn('echo o; echo e >&2'); " &
    "return r.code + ':' + JSON.stringify(r.stdout) + ':' + " &
    "JSON.stringify(r.stderr); })()") == "0:\"o\\n\":\"e\\n\""
  check runCode("(async () => { " &
    "return (await require('std/os').spawn('exit 3')).code; })()") ==
    "3"

test "os spawn streams chunks to callbacks":
  check runCode("(async () => { " &
    "let out = '', err = ''; " &
    "const r = await require('std/os').spawn(" &
    "'echo a; echo b >&2; echo c', " &
    "{onStdout: (s) => { out += s; }, " &
    "onStderr: (s) => { err += s; }}); " &
    "return r.code + ':' + JSON.stringify(out) + ':' + " &
    "JSON.stringify(err) + ':' + (out === r.stdout) + ':' + " &
    "(err === r.stderr); })()") ==
    "0:\"a\\nc\\n\":\"b\\n\":true:true"

test "os spawn closes stdin":
  check runCode("(async () => { " &
    "const r = await require('std/os').spawn('cat'); " &
    "return r.code + ':' + JSON.stringify(r.stdout); })()") ==
    "0:\"\""

test "os spawn rejects bad callbacks":
  expect CarneError:
    discard runCode(
      "require('std/os').spawn('echo hi', {onStdout: 42})")
  expect CarneError:
    discard runCode("require('std/os').spawn()")

test "os rejects bad arity and types":
  expect CarneError:
    discard runCode("require('std/os').readFile()")
  expect CarneError:
    discard runCode("require('std/os').readFile(42)")
  expect CarneError:
    discard runCode("require('std/os').writeFile('x')")

test "os spawn does not block the event loop":
  ## A timer must fire while the child is still running: spawn polls on
  ## the shared loop instead of waiting like exec.
  check runCode("""
    (async () => {
      let ticks = 0;
      const t = setInterval(() => { ticks++; }, 10);
      const r = await require('std/os').spawn('sleep 0.3; echo done');
      clearInterval(t);
      return r.code + ':' + r.stdout.trim() + ':' + (ticks >= 3);
    })()""") == "0:done:true"

test "os spawn reports a failing command through code and stderr":
  check runCode("""
    (async () => {
      const r = await require('std/os').spawn('carne_no_such_cmd_xyz');
      return (r.code !== 0) + ':' + (r.stderr.length > 0);
    })()""") == "true:true"

test "exec remains capture-only":
  check runCode("JSON.stringify(require('std/os').exec('echo hi'))") ==
    """{"code":0,"output":"hi\n"}"""
