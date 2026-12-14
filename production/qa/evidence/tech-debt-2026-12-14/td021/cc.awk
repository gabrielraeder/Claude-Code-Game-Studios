# rough cyclomatic count of KartBody::step_intent and the helpers: 1 + if/for/while/case/?/&&/|| + ERR_FAIL_COND guards (each an if)
# usage: awk -v FN=name -f cc.awk file.cpp
$0 ~ "^[A-Za-z].* KartBody::" FN "\\(" { inf = 1; n = 0; cc = 1 }
inf {
  n++; line = $0; sub(/\/\/.*$/, "", line); gsub(/"([^"\\]|\\.)*"/, "\"\"", line)
  cc += gsub(/(^|[^A-Za-z0-9_])(if|for|while|case)[[:space:]]*\(/, "&", line)
  cc += gsub(/ERR_FAIL_COND/, "&", line)
  cc += gsub(/\?/, "&", line); cc += gsub(/&&/, "&", line); cc += gsub(/\|\|/, "&", line)
  if ($0 ~ /^}/) { printf "%s lines=%d cc=%d\n", FN, n, cc; inf = 0 }
}
