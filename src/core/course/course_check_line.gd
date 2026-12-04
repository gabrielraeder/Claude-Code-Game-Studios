@tool
class_name CourseCheckLine
extends RefCounted
## One check line of CourseBuilder.build() (ADR-0004 sections 13-14): a check id, a verdict and a message that
## names the gates (by kk_index) or the input it is about. ADR-0005 prints each as
## `TRACK_IMPORT <verdict> I15.<check_id> <message>`, and a FAIL or NOT_ASSESSED refuses the file (ADR-0005
## section 5). An observation per check, not a verdict on the track: CourseBuildResult.ok() combines them.
## Core-rebuild story 029.
## [codeblock]
## for line in result.lines:
##     print(line.text())  # "PASS key_coverage every lap path crosses key groups [2, 4, 6] once each"
## [/codeblock]

## Verdicts, in ADR-0005's TrackCheckLine order. NOT_ASSESSED: an input the check needs is missing (never PASS).
enum Verdict { PASS, WARN, NOT_ASSESSED, FAIL }

## The check, one of CourseBuilder's CHECK_* ids.
var check_id: StringName = &""
## The outcome of the check.
var verdict: Verdict = Verdict.NOT_ASSESSED
## What the check saw: the offending gates by kk_index, or the reason it was not assessed.
var message: String = ""


## A new line for [param id] with [param v] and [param msg].
static func make(id: StringName, v: Verdict, msg: String) -> CourseCheckLine:
	var line: CourseCheckLine = CourseCheckLine.new()
	line.check_id = id
	line.verdict = v
	line.message = msg
	return line


## The line as printed: "<VERDICT> <check_id> <message>".
func text() -> String:
	return "%s %s %s" % [Verdict.keys()[verdict], check_id, message]
