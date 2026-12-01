# Carne std/buffer: high-performance binary + text primitives.
#
#   const buffer = require("std/buffer");
#   buffer.utf8EncodeInto(dst, offset, str) -> bytes written
#   buffer.utf8DecodeStrict(src, start, end) -> string
#
# utf8-only strict subset (not Node's Buffer): lone surrogates throw on
# encode; any malformed sequence throws on decode. Callers needing the
# ""-mapping (e.g. BSON) pre-check in JS, where it is a cheap regex.
# Short ASCII strings are faster in JS (latin fast paths); use these
# natives above ~32 chars / for bulk text.

import javascriptcore

import ../bridge

proc utf8ValidBytes(p: pointer, n: int): bool =
  ## Strict UTF-8 check over n bytes at p. Rejects overlongs,
  ## surrogate range (lone-surrogate detector on encode), code points
  ## above U+10FFFF, and stray continuation bytes. Empty input is valid.
  if n <= 0:
    return true
  if p == nil:
    return false
  let a = cast[ptr UncheckedArray[byte]](p)
  var i = 0
  while i < n:
    let b0 = int(a[i])
    var need = 0
    var lo = 0
    if b0 < 0x80:
      inc i
      continue
    elif b0 >= 0xC2 and b0 <= 0xDF:
      need = 1
      lo = 0x80
    elif b0 >= 0xE0 and b0 <= 0xEF:
      need = 2
      lo = 0x800
    elif b0 >= 0xF0 and b0 <= 0xF4:
      need = 3
      lo = 0x10000
    else:
      return false
    if i + need >= n:
      return false
    var cp = b0 and (0xFF shr (need + 1))
    for k in 1 .. need:
      let bx = int(a[i + k])
      if bx < 0x80 or bx > 0xBF:
        return false
      cp = (cp shl 6) or (bx and 0x3F)
    if cp < lo or cp > 0x10FFFF or (cp >= 0xD800 and cp <= 0xDFFF):
      return false
    i += 1 + need
  true

proc bufViewParam(ctx: JSContextRef; v: JSValueRef; fname, pname,
    docBlock: string; exception: ptr JSValueRef;
    p: var pointer; n: var int): bool =
  ## Live (ptr, len) of a Uint8Array/Uint8ClampedArray/ArrayBuffer
  ## without copying. The pointer is only valid until the next JS call;
  ## callers must finish all byte work before constructing results.
  ## False + JS throw on failure.
  if v == nil:
    throwTypeMismatch(ctx, fname, pname, "null", "Uint8Array",
      docBlock, exception)
    return false
  if JSValueGetType(ctx, v) != kJSTypeObject:
    throwTypeMismatch(ctx, fname, pname, jsKindName(ctx, v), "Uint8Array",
      docBlock, exception)
    return false
  let o = cast[JSObjectRef](v)
  var tex: JSValueRef = nil
  let t = JSValueGetTypedArrayType(ctx, v, addr tex)
  if tex != nil:
    throwError(ctx, fname & ": `" & pname & "` is unreadable",
      exception)
    return false
  case t
  of kJSTypedArrayTypeUint8Array, kJSTypedArrayTypeUint8ClampedArray:
    var lex: JSValueRef = nil
    n = int(JSObjectGetTypedArrayByteLength(ctx, o, addr lex))
    if lex != nil or n < 0:
      throwError(ctx, fname & ": `" & pname & "` is unreadable",
        exception)
      return false
    if n == 0:
      p = nil
      return true
    var pex: JSValueRef = nil
    p = JSObjectGetTypedArrayBytesPtr(ctx, o, addr pex)
    if pex != nil or p == nil:
      throwError(ctx, fname & ": `" & pname & "` is detached",
        exception)
      return false
    # BytesPtr addresses the buffer start; views (subarray) need
    # their byte offset applied.
    var oex: JSValueRef = nil
    let off = int(JSObjectGetTypedArrayByteOffset(ctx, o, addr oex))
    if oex != nil or off < 0:
      throwError(ctx, fname & ": `" & pname & "` is unreadable",
        exception)
      return false
    p = cast[pointer](cast[int](p) + off)
    true
  of kJSTypedArrayTypeArrayBuffer:
    var lex: JSValueRef = nil
    n = int(JSObjectGetArrayBufferByteLength(ctx, o, addr lex))
    if lex != nil or n < 0:
      throwError(ctx, fname & ": `" & pname & "` is unreadable",
        exception)
      return false
    if n == 0:
      p = nil
      return true
    var pex: JSValueRef = nil
    p = JSObjectGetArrayBufferBytesPtr(ctx, o, addr pex)
    if pex != nil or p == nil:
      throwError(ctx, fname & ": `" & pname & "` is detached",
        exception)
      return false
    true
  else:
    throwTypeMismatch(ctx, fname, pname, jsKindName(ctx, v), "Uint8Array",
      docBlock, exception)
    false

## Builds the std/buffer namespace object.
init proc(module: Module) =
  exportObject:

    module.registerFn utf8EncodeInto(dst: JSValueRef, offset: int,
        str: JSValueRef):
      ## buffer.utf8EncodeInto(dst, offset, str) -> bytes written.
      ## dst is a Uint8Array (clamped ok) or ArrayBuffer, str must be
      ## a string and lone-surrogate-free (throws otherwise).
      ## Bounds-checked.
      var p: pointer = nil
      var n = 0
      if not bufViewParam(ctx, dst, "buffer.utf8EncodeInto", "dst",
          docBlock, exception, p, n):
        return nil
      if offset < 0 or offset > n:
        throwError(ctx, "buffer.utf8EncodeInto: offset out of range",
          exception)
        return nil
      if str == nil or JSValueGetType(ctx, str) != kJSTypeString:
        throwTypeMismatch(ctx, "buffer.utf8EncodeInto", "str",
          if str == nil: "null" else: jsKindName(ctx, str), "string",
          docBlock, exception)
        return nil
      var ex: JSValueRef = nil
      let js = JSValueToStringCopy(ctx, str, addr ex)
      if ex != nil or js == nil:
        throwError(ctx,
          "buffer.utf8EncodeInto: str is not convertible to string",
          exception)
        return nil
      defer: JSStringRelease(js)
      # Lone-surrogate scan over UTF-16 before conversion (JSC maps
      # lones to U+FFFD in UTF-8, where they are undetectable).
      # Borrowed chars are valid until js is released (defer above).
      let ulen = int(JSStringGetLength(js))
      let uptr = JSStringGetCharactersPtr(js)
      if uptr != nil:
        let u = cast[ptr UncheckedArray[JSChar]](uptr)
        var i = 0
        var lone = false
        while i < ulen and not lone:
          let c = int(u[i])
          if c >= 0xD800 and c <= 0xDBFF:
            if i + 1 >= ulen:
              lone = true
            else:
              let lo = int(u[i + 1])
              if lo < 0xDC00 or lo > 0xDFFF:
                lone = true
              else:
                inc i
          elif c >= 0xDC00 and c <= 0xDFFF:
            lone = true
          inc i
        if lone:
          throwError(ctx,
            "buffer.utf8EncodeInto: string holds a lone surrogate",
            exception)
          return nil
      let s = $js
      if s.len > 0 and not utf8ValidBytes(unsafeAddr s[0], s.len):
        throwError(ctx,
          "buffer.utf8EncodeInto: string holds a lone surrogate",
          exception)
        return nil
      if offset + s.len > n:
        throwError(ctx,
          "buffer.utf8EncodeInto: destination too small", exception)
        return nil
      if s.len > 0:
        copyMem(cast[pointer](cast[int](p) + offset), unsafeAddr s[0],
          s.len)
      toJS(ctx, s.len)

    module.registerFn utf8DecodeStrict(data: JSValueRef, start: int,
        stop: int):
      ## buffer.utf8DecodeStrict(data, start, end) -> string.
      ## Throws on any malformed sequence (callers map to "" when
      ## they need the loose rule). Bounds-checked.
      var p: pointer = nil
      var n = 0
      if not bufViewParam(ctx, data, "buffer.utf8DecodeStrict", "data",
          docBlock, exception, p, n):
        return nil
      if start < 0 or stop < start or stop > n:
        throwError(ctx,
          "buffer.utf8DecodeStrict: range out of bounds", exception)
        return nil
      let m = stop - start
      if m == 0:
        return toJS(ctx, "")
      if not utf8ValidBytes(cast[pointer](cast[int](p) + start), m):
        throwError(ctx,
          "buffer.utf8DecodeStrict: invalid UTF-8 sequence", exception)
        return nil
      var s = newString(m)
      copyMem(addr s[0], cast[pointer](cast[int](p) + start), m)
      toJS(ctx, s)
