{ fetchFromGitHub, runCommand }:
let
  source = fetchFromGitHub {
    owner = "benjitaylor";
    repo = "skills";
    rev = "299140fafd08df55a9c234e610c3f64af3f45531";
    hash = "sha256-23vysV6e5emspdlr4lOfaKc205ZTbFr8SKICwT6hLyY=";
  };
in
runCommand "stageshow-1.1.1" { } ''
  mkdir -p "$out"
  cp -R ${source}/stageshow "$out/stageshow"
  cd "$out/stageshow"
  chmod u+w .
  # Keep upstream relative links valid and expose just one discoverable skill.
  mv SKILL.md upstream.md
  cp ${./SKILL.md} SKILL.md
  cp -R ${./solid} solid
  for file in references/{framing,craft,motion,looks,verify}.md kit/{ease,measure}.ts solid/README.md; do
    test -f "$file"
  done
  test "$(find . -name SKILL.md | wc -l)" -eq 1
''
