@tool
class_name CourseBuildResult
extends RefCounted
## What CourseBuilder.build() returns (ADR-0004 section 14): the baked CourseData, null unless ok(), and every
## check line in CourseBuilder's fixed order. Core-rebuild story 029.
## [codeblock]
## var result: CourseBuildResult = CourseBuilder.new().build(authoring, query, settings)
## if not result.ok():
##     for line in result.lines: print(line.text())
## [/codeblock]

## The baked course; null unless ok().
var course: CourseData = null
## Every check line, in CourseBuilder.CHECK_ORDER.
var lines: Array[CourseCheckLine] = []


## True when there is at least one line and no line is FAIL or NOT_ASSESSED (ADR-0005 section 5; GDD AC1).
func ok() -> bool:
	if lines.is_empty():
		return false
	for check in lines:
		if check.verdict == CourseCheckLine.Verdict.FAIL or check.verdict == CourseCheckLine.Verdict.NOT_ASSESSED:
			return false
	return true


## The first line with [param id], or null when there is none.
func line(id: StringName) -> CourseCheckLine:
	for l in lines:
		if l.check_id == id:
			return l
	return null
