# Applies one exact, unique replacement (\t \r \n escapes; LF strings also match a CRLF file). Exit 1 if not unique.
import sys
p, old, new = sys.argv[1], sys.argv[2].encode().decode('unicode_escape'), sys.argv[3].encode().decode('unicode_escape')
s = open(p, encoding='utf-8', newline='').read()
if '\r\n' in s:
    old = old.replace('\n', '\r\n'); new = new.replace('\n', '\r\n')
if s.count(old) != 1:
    sys.exit(1)
open(p, 'w', encoding='utf-8', newline='').write(s.replace(old, new))
