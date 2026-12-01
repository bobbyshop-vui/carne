import std/os
import unittest

import carne
import carne/modules
import carne/pkg/stdsync

let stdHome = getTempDir() / "carne_std_url"
removeDir(stdHome)
createDir(stdJsStore(stdHome))
copyFile(currentSourcePath.parentDir() / ".." / "src" / "carne" /
  "std" / "js" / "url.js", stdJsStore(stdHome) / "url.js")
initStdDispatcher(stdHome)

test "url parse exposes parts":
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'https://user:pw@host:8080/p?q=1#frag'))") ==
    """{"scheme":"https","username":"user","password":"pw",""" &
    """"hostname":"host","port":8080,"path":"/p",""" &
    """"query":[{"key":"q","value":"1"}],"fragment":"frag",""" &
    """"isAbsolute":true}"""

test "url parse relative stays relative":
  check runCode(
    "JSON.stringify(require('std/url').parse('/a/b?x=1'))") ==
    """{"scheme":"","hostname":"","path":"/a/b",""" &
    """"query":[{"key":"x","value":"1"}],"isAbsolute":false}"""

test "url format roundtrips parse":
  check runCode(
    "const u = require('std/url'); " &
    "u.format(u.parse('https://user@host:8080/p?q=1#frag'))") ==
    "https://user@host:8080/p?q=1#frag"

test "url query helpers":
  check runCode(
    "JSON.stringify(require('std/url').parseQuery('a=1&b='))") ==
    """[{"key":"a","value":"1"},{"key":"b","value":""}]"""
  check runCode(
    "require('std/url').stringifyQuery([{key:'a',value:'1'}," &
    "{key:'b',value:'x y'}])") == "a=1&b=x+y"

test "url encode and decode":
  check runCode("require('std/url').encode('a b/c')") == "a%20b%2Fc"
  check runCode("require('std/url').decode('a%20b%2Fc')") == "a b/c"

test "url format validates port":
  expect CarneError:
    discard runCode("require('std/url').format({hostname:'h',port:0})")
  expect CarneError:
    discard runCode("require('std/url').format('nope')")

test "url parse matches recorded oracle":
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """s:p?q r""" & "'))") ==
    """{"scheme":"s","hostname":"","path":"p","query":[{"key":"q r","value":""}],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """s:///p""" & "'))") ==
    """{"scheme":"s","hostname":"","path":"/p","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """//""" & "'))") ==
    """{"scheme":"","hostname":"","path":"","query":[],"isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """mailto:u:p@h""" & "'))") ==
    """{"scheme":"mailto","username":"u","password":"p","hostname":"h","path":"","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """mailto:@b""" & "'))") ==
    """{"scheme":"mailto","hostname":"b","path":"","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://h:-1/""" & "'))") ==
    """{"scheme":"http","hostname":"h","port":-1,"path":"/","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """HTTP://H/P""" & "'))") ==
    """{"scheme":"HTTP","hostname":"H","path":"/P","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """s:[::1]/p""" & "'))") ==
    """{"scheme":"s","hostname":"","path":"[::1]/p","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://[::1]extra/""" & "'))") ==
    """{"scheme":"http","hostname":"::1extra","path":"/","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://h:0/""" & "'))") ==
    """{"scheme":"http","hostname":"h","port":0,"path":"/","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """s:/abs""" & "'))") ==
    """{"scheme":"s","hostname":"","path":"/abs","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """#a#b""" & "'))") ==
    """{"scheme":"","hostname":"","path":"","query":[],"fragment":"a#b","isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://u::p@h/""" & "'))") ==
    """{"scheme":"http","username":"u","password":"p","hostname":"h","path":"/","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """mailto://h""" & "'))") ==
    """{"scheme":"mailto","hostname":"h","path":"","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """#f""" & "'))") ==
    """{"scheme":"","hostname":"","path":"","query":[],"fragment":"f","isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """""" & "'))") ==
    """{"scheme":"","hostname":"","path":"","query":[],"isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://h]/""" & "'))") ==
    """{"scheme":"http","hostname":"h","path":"/","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """?&""" & "'))") ==
    """{"scheme":"","hostname":"","path":"","query":[],"isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://h:+1/""" & "'))") ==
    """{"scheme":"http","hostname":"h","port":1,"path":"/","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """s:u@h/p?q#f""" & "'))") ==
    """{"scheme":"s","hostname":"","path":"u@h/p","query":[{"key":"q","value":""}],"fragment":"f","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """?q""" & "'))") ==
    """{"scheme":"","hostname":"","path":"","query":[{"key":"q","value":""}],"isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """file:///etc/hosts""" & "'))") ==
    """{"scheme":"file","hostname":"","path":"/etc/hosts","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """%41""" & "'))") ==
    """{"scheme":"","hostname":"","path":"%41","query":[],"isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """s:u:p@h:1/p""" & "'))") ==
    """{"scheme":"s","hostname":"","path":"u:p@h:1/p","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """MAILTO:x@y""" & "'))") ==
    """{"scheme":"MAILTO","username":"x","hostname":"y","path":"","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """?""" & "'))") ==
    """{"scheme":"","hostname":"","path":"","query":[],"isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """s: a""" & "'))") ==
    """{"scheme":"s","hostname":"","path":" a","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """%%""" & "'))") ==
    """{"scheme":"","hostname":"","path":"%%","query":[],"isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """ftp://u:p@h:21/d""" & "'))") ==
    """{"scheme":"ftp","username":"u","password":"p","hostname":"h","port":21,"path":"/d","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://h/a+b""" & "'))") ==
    """{"scheme":"http","hostname":"h","path":"/a+b","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """a/b@c""" & "'))") ==
    """{"scheme":"","hostname":"","path":"a/b@c","query":[],"isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """a%2Fb""" & "'))") ==
    """{"scheme":"","hostname":"","path":"a%2Fb","query":[],"isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://h""" & "'))") ==
    """{"scheme":"http","hostname":"h","path":"","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://h:1:2/""" & "'))") ==
    """{"scheme":"http","hostname":"h","port":12,"path":"/","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """%""" & "'))") ==
    """{"scheme":"","hostname":"","path":"%","query":[],"isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://:p:q@h/""" & "'))") ==
    """{"scheme":"http","password":"pq","hostname":"h","path":"/","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """s:h:80/p""" & "'))") ==
    """{"scheme":"s","hostname":"","path":"h:80/p","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """mailto:a@b@c@d""" & "'))") ==
    """{"scheme":"mailto","username":"c","hostname":"d","path":"","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://h/%zz""" & "'))") ==
    """{"scheme":"http","hostname":"h","path":"/%zz","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://h:65535/""" & "'))") ==
    """{"scheme":"http","hostname":"h","port":65535,"path":"/","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """x1://[::1]:1/p""" & "'))") ==
    """{"scheme":"x1","hostname":"::1","port":1,"path":"/p","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """ftp:/a?b?=x#f""" & "'))") ==
    """{"scheme":"ftp","hostname":"","path":"/a","query":[{"key":"b?","value":"x"}],"fragment":"f","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """ftp://h:80/@?k=%C3%A9#%41""" & "'))") ==
    """{"scheme":"ftp","hostname":"h","port":80,"path":"/@","query":[{"key":"k","value":"é"}],"fragment":"%41","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """+s://u:p@h/@#%41""" & "'))") ==
    """{"scheme":"+s","username":"u","password":"p","hostname":"h","path":"/@","query":[],"fragment":"%41","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """HtTp://h_/p?a+b=c+d#f#g""" & "'))") ==
    """{"scheme":"HtTp","hostname":"h_","path":"/p","query":[{"key":"a b","value":"c d"}],"fragment":"f#g","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://u:p@h/%41?a&&b#f""" & "'))") ==
    """{"scheme":"http","username":"u","password":"p","hostname":"h","path":"/%41","query":[{"key":"a","value":""},{"key":"b","value":""}],"fragment":"f","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """+s://h/%41?a#f#g""" & "'))") ==
    """{"scheme":"+s","hostname":"h","path":"/%41","query":[{"key":"a","value":""}],"fragment":"f#g","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """x1://h_/@?a=1&b=#%41""" & "'))") ==
    """{"scheme":"x1","hostname":"h_","path":"/@","query":[{"key":"a","value":"1"},{"key":"b","value":""}],"fragment":"%41","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """a://a b/p?k=%C3%A9#f""" & "'))") ==
    """{"scheme":"a","hostname":"a b","path":"/p","query":[{"key":"k","value":"é"}],"fragment":"f","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://[::1]/?a=1#%41""" & "'))") ==
    """{"scheme":"http","hostname":"::1","path":"/","query":[{"key":"a","value":"1"}],"fragment":"%41","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """ftp://u:p:q@h/a b?a&&b#f#g""" & "'))") ==
    """{"scheme":"ftp","username":"u","password":"pq","hostname":"h","path":"/a b","query":[{"key":"a","value":""},{"key":"b","value":""}],"fragment":"f#g","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """//h:/a b#f""" & "'))") ==
    """{"scheme":"","hostname":"h","path":"/a b","query":[],"fragment":"f","isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://a b/a:b?a=1&b=#%41""" & "'))") ==
    """{"scheme":"http","hostname":"a b","path":"/a:b","query":[{"key":"a","value":"1"},{"key":"b","value":""}],"fragment":"%41","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """https://a@b@c/""" & "'))") ==
    """{"scheme":"https","username":"b","hostname":"c","path":"/","query":[],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """a://[::1]:1/a:b?x=%zz#f""" & "'))") ==
    """{"scheme":"a","hostname":"::1","port":1,"path":"/a:b","query":[{"key":"x","value":"%zz"}],"fragment":"f","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """a://h:#%41""" & "'))") ==
    """{"scheme":"a","hostname":"h","path":"","query":[],"fragment":"%41","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """a://h_/p?=x#f#g""" & "'))") ==
    """{"scheme":"a","hostname":"h_","path":"/p","query":[{"key":"","value":"x"}],"fragment":"f#g","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://u:p:q@h/%41?a+b=c+d#%41""" & "'))") ==
    """{"scheme":"http","username":"u","password":"pq","hostname":"h","path":"/%41","query":[{"key":"a b","value":"c d"}],"fragment":"%41","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """//h:/?a=%FF#f#g""" & "'))") ==
    """{"scheme":"","hostname":"h","path":"/","query":[{"key":"a","value":""}],"fragment":"f#g","isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """mailto://h:80/?k=%C3%A9#f#g""" & "'))") ==
    """{"scheme":"mailto","hostname":"h/","port":80,"path":"","query":[{"key":"k","value":"é"}],"fragment":"f#g","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """+s://xn--nxasmq6b/a b?k=%C3%A9#f""" & "'))") ==
    """{"scheme":"+s","hostname":"xn--nxasmq6b","path":"/a b","query":[{"key":"k","value":"é"}],"fragment":"f","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """https://[::1]/?k=%C3%A9#f""" & "'))") ==
    """{"scheme":"https","hostname":"::1","path":"/","query":[{"key":"k","value":"é"}],"fragment":"f","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """x1://[::1]:1/#f#g""" & "'))") ==
    """{"scheme":"x1","hostname":"::1","port":1,"path":"/","query":[],"fragment":"f#g","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """+s:/?a=%FF#%41""" & "'))") ==
    """{"scheme":"+s","hostname":"","path":"/","query":[{"key":"a","value":""}],"fragment":"%41","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """mailto://h:/%41?q=%41#f#g""" & "'))") ==
    """{"scheme":"mailto","hostname":"h/%41","path":"","query":[{"key":"q","value":"A"}],"fragment":"f#g","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """ftp://u:p@h/?a+b=c+d#%41""" & "'))") ==
    """{"scheme":"ftp","username":"u","password":"p","hostname":"h","path":"/","query":[{"key":"a b","value":"c d"}],"fragment":"%41","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """mailto://u:p@h/a?b?a+b=c+d#f#g""" & "'))") ==
    """{"scheme":"mailto","username":"u","password":"p","hostname":"h/a","path":"","query":[{"key":"b?a b","value":"c d"}],"fragment":"f#g","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """//u:p@h/?a#%41""" & "'))") ==
    """{"scheme":"","username":"u","password":"p","hostname":"h","path":"/","query":[{"key":"a","value":""}],"fragment":"%41","isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """mailto://u:p@h/a?b?a=%FF""" & "'))") ==
    """{"scheme":"mailto","username":"u","password":"p","hostname":"h/a","path":"","query":[{"key":"b?a","value":""}],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://u:p@h/p?x=%zz""" & "'))") ==
    """{"scheme":"http","username":"u","password":"p","hostname":"h","path":"/p","query":[{"key":"x","value":"%zz"}],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """x1://u:p@h/?a=1&b=#f""" & "'))") ==
    """{"scheme":"x1","username":"u","password":"p","hostname":"h","path":"/","query":[{"key":"a","value":"1"},{"key":"b","value":""}],"fragment":"f","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """x1://u@h/a?b?a+b=c+d#f""" & "'))") ==
    """{"scheme":"x1","username":"u","hostname":"h","path":"/a","query":[{"key":"b?a b","value":"c d"}],"fragment":"f","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """+s://a@b@c/a b?=x#f#g""" & "'))") ==
    """{"scheme":"+s","username":"b","hostname":"c","path":"/a b","query":[{"key":"","value":"x"}],"fragment":"f#g","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """a://u:p:q@h/a b?a&&b#%41""" & "'))") ==
    """{"scheme":"a","username":"u","password":"pq","hostname":"h","path":"/a b","query":[{"key":"a","value":""},{"key":"b","value":""}],"fragment":"%41","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """a://h/?k=%C3%A9#f#g""" & "'))") ==
    """{"scheme":"a","hostname":"h","path":"/","query":[{"key":"k","value":"é"}],"fragment":"f#g","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """mailto://a b/@?k=%C3%A9#%41""" & "'))") ==
    """{"scheme":"mailto","username":"a b/","hostname":"","path":"","query":[{"key":"k","value":"é"}],"fragment":"%41","isAbsolute":false}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """http://a@b@c#f""" & "'))") ==
    """{"scheme":"http","username":"b","hostname":"c","path":"","query":[],"fragment":"f","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """x1://h:/@?=x#f#g""" & "'))") ==
    """{"scheme":"x1","hostname":"h","path":"/@","query":[{"key":"","value":"x"}],"fragment":"f#g","isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """https://h://p?a=1""" & "'))") ==
    """{"scheme":"https","hostname":"h","path":"//p","query":[{"key":"a","value":"1"}],"isAbsolute":true}"""
  check runCode(
    "JSON.stringify(require('std/url').parse(" &
    "'" & """https://h_/a?b?a+b=c+d#f""" & "'))") ==
    """{"scheme":"https","hostname":"h_","path":"/a","query":[{"key":"b?a b","value":"c d"}],"fragment":"f","isAbsolute":true}"""

test "url parse throws like the oracle":
  expect CarneError:
    discard runCode("require('std/url').parse('" & """mailto::b""" & "')")
  expect CarneError:
    discard runCode("require('std/url').parse('" & """http://h: 80/""" & "')")
  expect CarneError:
    discard runCode("require('std/url').parse('" & """http://h:99999999999999999999/""" & "')")
  expect CarneError:
    discard runCode("require('std/url').parse('" & """http://h:abc/""" & "')")
  expect CarneError:
    discard runCode("require('std/url').parse('" & """HTTP://U:P@H:A/""" & "')")
  expect CarneError:
    discard runCode("require('std/url').parse('" & """http://user@host:1,2/""" & "')")
  expect CarneError:
    discard runCode("require('std/url').parse('" & """http://h: 1/""" & "')")
  expect CarneError:
    discard runCode("require('std/url').parse('" & """http://h:1 /""" & "')")
