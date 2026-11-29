import std/[os, unittest]
import pkg/openparser/json

import carne/pkg/publish
import carne/pkg/pkgmanifest

test "splitPublishTags handles commas, spaces and dupes":
  check splitPublishTags("web,library,wrapper") == @["web", "library", "wrapper"]
  check splitPublishTags("web library wrapper") == @["web", "library", "wrapper"]
  check splitPublishTags("web,, web  ,library,web") == @["web", "library"]
  check splitPublishTags("") == newSeq[string]()
  check splitPublishTags(" ,  , ") == newSeq[string]()

test "normalizeRepoUrl strips .git and maps scp/ssh to https":
  check normalizeRepoUrl("https://github.com/openpeeps/greet.git") ==
    "https://github.com/openpeeps/greet"
  check normalizeRepoUrl("git@github.com:openpeeps/greet.git") ==
    "https://github.com/openpeeps/greet"
  check normalizeRepoUrl("ssh://git@github.com/openpeeps/greet.git") ==
    "https://github.com/openpeeps/greet"

test "normalizeRepoUrl rejects credentials and garbage":
  expect ValueError:
    discard normalizeRepoUrl("https://user@github.com/openpeeps/greet")
  expect ValueError:
    discard normalizeRepoUrl("not a url at all !!!")
  expect ValueError:
    discard normalizeRepoUrl("")

test "forge aliases expand, unknown shapes raise":
  check expandPublishForgeAlias("gh:openpeeps/greet") ==
    "https://github.com/openpeeps/greet"
  check expandPublishForgeAlias("gl:group/sub/repo") ==
    "https://gitlab.com/group/sub/repo"
  expect ValueError:
    discard expandPublishForgeAlias("gitea:user/repo")
  check isPublishForgeAliasShape("gh:user/repo")
  check not isPublishForgeAliasShape("https://github.com/user/repo")
  check not isPublishForgeAliasShape("git@github.com:user/repo")
  check resolveRepoUrl("gh:openpeeps/greet") ==
    "https://github.com/openpeeps/greet"
  check resolveRepoUrl("https://github.com/openpeeps/greet.git") ==
    "https://github.com/openpeeps/greet"

test "publishEntry builds the registry schema":
  let entry = publishEntry("greet", "https://github.com/openpeeps/greet",
    "Say hi from Carne", "MIT", "https://github.com/openpeeps/greet",
    @["carne", "greet"])
  check entry["name"].getStr == "greet"
  check entry["url"].getStr == "https://github.com/openpeeps/greet"
  check entry["method"].getStr == "git"
  check entry["tags"].len == 2
  check entry["description"].getStr == "Say hi from Carne"
  check entry["license"].getStr == "MIT"
  check entry["web"].getStr == "https://github.com/openpeeps/greet"

test "entryExists finds names, misses others":
  let arr = %*[
    {"name": "greet", "url": "https://github.com/openpeeps/greet"},
    {"name": "concarne", "url": "https://github.com/georgelemon/concarne"}
  ]
  check entryExists(arr, "concarne")
  check not entryExists(arr, "kapsis")
  check not entryExists(newJArray(), "kapsis")
  check not entryExists(%*{"name": "greet"}, "other")

test "insertEntrySorted keeps name order and skips dupes":
  var arr = %*[
    {"name": "concarne"}, {"name": "greet"}
  ]
  insertEntrySorted(arr, %*{"name": "apple"})
  check arr[0]["name"].getStr == "apple"
  check arr[1]["name"].getStr == "concarne"
  check arr[2]["name"].getStr == "greet"
  insertEntrySorted(arr, %*{"name": "mango"})
  check arr[3]["name"].getStr == "mango"
  let before = arr.len
  insertEntrySorted(arr, %*{"name": "greet"})
  check arr.len == before

test "manifestKeywords reads, cleans and validates":
  check manifestKeywords(fromJson("""{"keywords": ["carne", " http "]}""")) ==
    @["carne", "http"]
  check manifestKeywords(fromJson("""{"keywords": ["a", "a", "", "b"]}""")) ==
    @["a", "b"]
  check manifestKeywords(fromJson("""{"name": "x"}""")) == newSeq[string]()
  expect ValueError:
    discard manifestKeywords(fromJson("""{"keywords": "carne"}"""))
  expect ValueError:
    discard manifestKeywords(fromJson("""{"keywords": [42]}"""))

test "manifestHomepage reads the homepage string":
  check manifestHomepage(fromJson(
    """{"homepage": "https://github.com/openpeeps/greet"}""")) ==
    "https://github.com/openpeeps/greet"
  check manifestHomepage(fromJson("""{"name": "x"}""")) == ""

test "tokens passwords must exceed 5 chars":
  expect ValueError:
    checkTokensPassword("12345")
  expect ValueError:
    checkTokensPassword("")
  checkTokensPassword("123456")

test "encrypt/decrypt roundtrip":
  let content = encryptTokens("ghp_test123", "secret1")
  check tokensContentEncrypted(content)
  check decryptTokens(content, "secret1") == "ghp_test123"

test "encrypt rejects short passwords and empty tokens":
  expect ValueError:
    discard encryptTokens("ghp_x", "12345")
  expect ValueError:
    discard encryptTokens("   ", "longenough")

test "decrypt rejects wrong passwords":
  let content = encryptTokens("ghp_test123", "secret1")
  expect ValueError:
    discard decryptTokens(content, "wrongpw")

test "decrypt reads legacy plaintext":
  check not tokensContentEncrypted("# secrets\n\n  ghp_test123  \nsecond\n")
  check decryptTokens("# secrets\n\n  ghp_test123  \nsecond\n", "anything") ==
    "ghp_test123"

test "decrypt rejects corrupt and empty files":
  expect ValueError:
    discard decryptTokens("v1:xchacha20-poly1305:argon2id\nsalt:zz\n", "longenough")
  expect ValueError:
    discard decryptTokens("", "longenough")
  expect ValueError:
    discard decryptTokens("# only a comment\n  \n", "longenough")

test "writeTokensFile writes encrypted 600 file":
  let dir = getTempDir() / "carne_tokens_write"
  if dirExists(dir):
    removeDir(dir)
  createDir(dir)
  defer: removeDir(dir)
  let f = dir / ".tokens"
  writeTokensFile(f, "ghp_test123", "secret1")
  let content = readFile(f)
  check tokensContentEncrypted(content)
  check decryptTokens(content, "secret1") == "ghp_test123"
  check getFilePermissions(f) == {fpUserRead, fpUserWrite}
  expect ValueError:
    writeTokensFile(f, "ghp_test123", "short")

test "tokensFilePath honors an explicit home":
  check tokensFilePath("/tmp/fakehome") == "/tmp/fakehome" / ".tokens"

test "redactCredentials strips userinfo from URLs":
  check redactCredentials(
    "error: git push -q https://ghp_secret123@github.com/u/r main failed: To https://github.com/u/r") ==
    "error: git push -q https://github.com/u/r main failed: To https://github.com/u/r"
  check redactCredentials("no URLs here") == "no URLs here"
  check redactCredentials("https://github.com/u/r") == "https://github.com/u/r"
  check redactCredentials("http://tok@host/x and https://a:b@h/y") ==
    "http://host/x and https://h/y"

test "needsWorkflowScopeHint fires on scope denial":
  check needsWorkflowScopeHint(
    "refusing to allow a Personal Access Token to create or update workflow `.github/workflows/pr.yml` without `workflow` scope")
  check not needsWorkflowScopeHint("remote: Repository not found.")
  check not needsWorkflowScopeHint("")

test "publishCommand dry-run prints the entry offline":
  let dir = getTempDir() / "carne_publish_dryrun"
  if dirExists(dir):
    removeDir(dir)
  createDir(dir)
  defer: removeDir(dir)
  writeFile(dir / "package.json", """{
    "name": "greet", "version": "0.1.0",
    "description": "Say hi", "license": "MIT",
    "keywords": ["carne", "greet"],
    "homepage": "https://github.com/openpeeps/greet"
  }""")
  # No git remote here: --url override keeps the dry run hermetic.
  check publishCommand(dir, (tags: "", web: "",
    urlOverride: "https://github.com/openpeeps/greet",
    dryRun: true, yesMode: false)) == 0

test "publishCommand refuses undescribed and keywordless packages":
  let dir = getTempDir() / "carne_publish_refuse"
  if dirExists(dir):
    removeDir(dir)
  createDir(dir)
  defer: removeDir(dir)
  writeFile(dir / "package.json", """{
    "name": "greet", "version": "0.1.0", "license": "MIT",
    "keywords": ["carne"]
  }""")
  check publishCommand(dir, (tags: "", web: "",
    urlOverride: "https://github.com/openpeeps/greet",
    dryRun: true, yesMode: false)) == 1
  writeFile(dir / "package.json", """{
    "name": "greet", "version": "0.1.0",
    "description": "Say hi", "license": "MIT"
  }""")
  check publishCommand(dir, (tags: "", web: "",
    urlOverride: "https://github.com/openpeeps/greet",
    dryRun: true, yesMode: false)) == 1

test "publishCommand needs a remote or --url":
  let dir = getTempDir() / "carne_publish_noremote"
  if dirExists(dir):
    removeDir(dir)
  createDir(dir)
  defer: removeDir(dir)
  writeFile(dir / "package.json", """{
    "name": "greet", "version": "0.1.0",
    "description": "Say hi", "license": "MIT",
    "keywords": ["carne"]
  }""")
  check publishCommand(dir, (tags: "", web: "", urlOverride: "",
    dryRun: true, yesMode: false)) == 1
