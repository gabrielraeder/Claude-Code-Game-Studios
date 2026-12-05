# Story 032 revise: the refused-crossing "wiggle"

**Owner decision 2026-12-05: option (a)**, implemented in `course_tables.h/.cpp` (`refused_key_next`), single field, stacked refusals restore 0.

**What happens today.** The rule is the frozen `LapCounter` rule, ported exactly (ADR-0004 §5, GDD §3.3.2).

1. A refused forward line crossing sets `invalid_wraps += 1` and `key_next = 0`.
2. The backward crossing that undoes it does `invalid_wraps -= 1` and then `key_next = key_groups.size()`.
3. So the next forward crossing counts the lap. That is lap n + 1, and a new lap if it beats `max_lap`.

This happens on two paths:
- **Plain line wiggle.** Cut past a key, cross the line (refused), reverse, cross again.
- **Gate-0 wrapped respawn wiggle.** Fall with safe gate 0, respawn behind the line, then forward (refused), back, forward.

`test_refused_crossing_wiggle_current_frozen_behaviour_pending_owner_decision` pins both paths. The tests for a fixed rule are in `wiggle_if_fixed_tests.gd.txt`.

"On main" for a respawn fallback is verified at bake time by story 030's `track_check`. The runtime check (each fallback is its own fallback) is structural only.

Both options are code in `native/src/course/course_tables.h` / `course_tables.cpp`, inside the per-tick region; neither allocates. Each also needs ADR-0004 §5 and GDD §3.3.2 amended, and the owner decides.

## Option (a): save `key_next` at refusal and restore it on undo

Add one field to `ProgressState`:

```cpp
	/// key_next before the latest refused forward line crossing; restored when a backward crossing undoes it.
	int64_t refused_key_next = 0;
```

Then change `line_forward`'s refused branch and `line_backward`:

```cpp
	} else {
		r_st.refused_key_next = r_st.key_next;   // NEW
		r_st.rejected_crossings += 1;
		r_st.invalid_wraps += 1;
		r_st.crossing_rejected = true;
		r_snap = true;
	}
	r_st.key_next = 0;
}

inline void line_backward(const CourseTables &p_c, ProgressState &r_st, bool &r_snap) {
	if (r_st.invalid_wraps > 0) {
		r_st.invalid_wraps -= 1;
		r_st.key_next = r_st.refused_key_next;   // NEW: back to the keys the kart really had
	} else {
		r_st.lap -= 1;
		r_st.line_crossed = -1;
		r_st.key_next = (int64_t)p_c.key_groups.size();
	}
	r_snap = true;
}
```

`init_grid_progress` and `ProgressState()` start `refused_key_next` at 0. `relocate` keeps it.

**Consequences:**
- The undo puts the kart exactly back in its pre-refusal key state, so it must still cross the key it missed.
- `distance` after the undo is raw with that `key_next`. When it is above 0 there is no wrap reading, so the snap jumps one lap up. That is the same as today's undo.
- One saved value covers one refusal. With two stacked refusals (`invalid_wraps` 2), the second save holds 0, so undoing both restores 0, not the first saved value. That is safe: it is never more keys than the kart had. A full fix would need a small fixed-size stack, bounded by a constant.

## Option (b): the undo leaves `key_next` at 0

Only `line_backward` changes:

```cpp
inline void line_backward(const CourseTables &p_c, ProgressState &r_st, bool &r_snap) {
	if (r_st.invalid_wraps > 0) {
		r_st.invalid_wraps -= 1;
		r_st.key_next = 0;                                   // NEW: undoing a refusal credits no key
	} else {
		r_st.lap -= 1;
		r_st.line_crossed = -1;
		r_st.key_next = (int64_t)p_c.key_groups.size();
	}
	r_snap = true;
}
```

**Consequences:**
- There is no new state.
- After the undo the kart is behind the line with `key_next` 0. The story 030 wrap allowance reads it as s − lap_length, so `distance` is continuous with the snapped refusal.
- Its next forward crossing is refused again (`invalid_wraps` +1), and it earns the lap only after a full lap of keys. So a wiggle costs a lap, rather than earning one.
- A legitimate "missed a key, back up to it" recovery still works: reverse over the line (undo), keep reversing over the missed key (`key_next` stays 0, since the backward key rule needs `key_next` > 0), then drive forward over it. With `key_next` 0, though, that forward crossing counts only if it is `key_groups[0]`. So the kart must in practice drive a full lap.
- Stricter than (a).
