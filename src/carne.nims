--mm:arc
--threads:on
--define:boogieNoCrashHandlers
--define:features.nimcypher.nimsimd
--define:features.nimcypher.nimdynasm

when defined(release):
  --define:danger
  --passC:"-O3"