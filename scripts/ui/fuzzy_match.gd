class_name FuzzyMatch
extends RefCounted
## fzf-style fuzzy matching: every character of the query must appear in the text, in order, not necessarily next
## to each other. Matches that are consecutive, or start at the beginning of a word (after `_`, `-`, `.`, space,
## `/`), score higher; skipped characters cost a little. Case-insensitive.
## A query of several words (separated by spaces) needs every word to match; the scores add up.
##
## This is a plain GDScript matcher: as far as I know Godot's own fuzzy search (the editor's Quick Open) is not
## exposed to scripts. `score()` is the one function to swap if that changes.

const NO_MATCH := -1.0e9
const MATCH := 1.0 ## every matched character
const BOUNDARY := 3.0 ## matched character starts a word
const CONSECUTIVE := 2.5 ## matched right after the previous matched character
const GAP := 0.4 ## per skipped character between two matches
const LEAD := 0.15 ## per skipped character before the first match

## Score of `query` against `text` (higher = better), or NO_MATCH. An empty query matches everything with 0.
static func score(query: String, text: String) -> float:
	var terms := query.strip_edges().split(" ", false)
	if terms.is_empty():
		return 0.0
	var total := 0.0
	for term in terms:
		var s := _term(term, text)
		if s <= NO_MATCH * 0.5:
			return NO_MATCH
		total += s
	return total - text.length() * 0.02 # among equals, the shorter name wins

static func matches(query: String, text: String) -> bool:
	return score(query, text) > NO_MATCH * 0.5

static func _is_sep(c: int) -> bool:
	return c == 95 or c == 45 or c == 46 or c == 32 or c == 47 # _ - . space /

static func _term(q: String, text: String) -> float:
	var t := text.to_lower()
	q = q.to_lower()
	var n := q.length()
	var m := t.length()
	if n == 0:
		return 0.0
	if n > m:
		return NO_MATCH
	var half := NO_MATCH * 0.5
	var prev := PackedFloat64Array()
	var cur := PackedFloat64Array()
	prev.resize(m)
	cur.resize(m)
	prev.fill(NO_MATCH)
	for i in n:
		cur.fill(NO_MATCH)
		var qc := q.unicode_at(i)
		var run := NO_MATCH # best of prev[k] + GAP * k over k <= j - 2
		for j in m:
			if j >= 2 and prev[j - 2] > half:
				run = maxf(run, prev[j - 2] + GAP * (j - 2))
			if t.unicode_at(j) != qc:
				continue
			var best := NO_MATCH
			if i == 0:
				best = -LEAD * j
			else:
				if j >= 1 and prev[j - 1] > half:
					best = prev[j - 1] + CONSECUTIVE
				if run > half:
					best = maxf(best, run - GAP * (j - 1))
			if best <= half:
				continue
			var bonus := MATCH
			if j == 0 or _is_sep(t.unicode_at(j - 1)):
				bonus += BOUNDARY
			cur[j] = best + bonus
		var swap := prev
		prev = cur
		cur = swap
	var result := NO_MATCH
	for j in m:
		result = maxf(result, prev[j])
	return result
