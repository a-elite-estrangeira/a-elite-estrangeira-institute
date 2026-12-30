use std::time::{Duration, Instant};

use crate::shell::mission_tabs::MAX_EXTERNAL_TABS;

pub(crate) const ROTATE_PERIOD: Duration = Duration::from_millis(6_000);
pub(crate) const ROTATE_ANIMATION: Duration = Duration::from_millis(1_400);
pub(crate) const ROTATE_FRAME: Duration = Duration::from_millis(16);
pub(crate) const ROTATE_SWING_PX: f64 = 36.0;

pub(crate) fn next_split_cell(cell: usize) -> usize {
    match cell {
        0 => 1,
        1 => 3,
        3 => 2,
        _ => 0,
    }
}

pub(crate) fn swing_position(from: (f64, f64), to: (f64, f64), progress: f64) -> (f64, f64, f64) {
    let t = progress.clamp(0.0, 1.0);
    if t == 0.0 {
        return (from.0, from.1, 1.0);
    }
    if t == 1.0 {
        return (to.0, to.1, 1.0);
    }
    let back = 1.2;
    let eased = 1.0 + (back + 1.0) * (t - 1.0).powi(3) + back * (t - 1.0).powi(2);
    let dx = to.0 - from.0;
    let dy = to.1 - from.1;
    let length = (dx * dx + dy * dy).sqrt().max(1.0);
    let swing = (std::f64::consts::PI * t).sin() * ROTATE_SWING_PX;
    (
        from.0 + dx * eased - dy / length * swing,
        from.1 + dy * eased + dx / length * swing,
        1.0 - 0.04 * (std::f64::consts::PI * t).sin(),
    )
}

pub(crate) struct SplitRotation {
    pub(crate) enabled: bool,
    pub(crate) cells: [usize; MAX_EXTERNAL_TABS],
    pub(crate) from: [usize; MAX_EXTERNAL_TABS],
    pub(crate) to: [usize; MAX_EXTERNAL_TABS],
    pub(crate) started: Option<Instant>,
    pub(crate) next_at: Option<Instant>,
}

impl SplitRotation {
    pub(crate) fn new() -> Self {
        Self {
            enabled: false,
            cells: [0, 1, 2, 3],
            from: [0, 1, 2, 3],
            to: [0, 1, 2, 3],
            started: None,
            next_at: None,
        }
    }

    pub(crate) fn deadline(&self) -> Option<Instant> {
        if !self.enabled {
            return None;
        }
        match self.started {
            Some(_) => Some(Instant::now() + ROTATE_FRAME),
            None => self.next_at,
        }
    }

    pub(crate) fn reset(&mut self) {
        self.enabled = false;
        self.cells = [0, 1, 2, 3];
        self.from = self.cells;
        self.to = self.cells;
        self.started = None;
        self.next_at = None;
    }

    pub(crate) fn stop(&mut self) {
        if self.started.is_some() {
            self.cells = self.to;
        }
        self.enabled = false;
        self.from = self.cells;
        self.to = self.cells;
        self.started = None;
        self.next_at = None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn split_rotation_walks_the_four_corners_clockwise() {
        assert_eq!(next_split_cell(0), 1);
        assert_eq!(next_split_cell(1), 3);
        assert_eq!(next_split_cell(3), 2);
        assert_eq!(next_split_cell(2), 0);
        let mut cells = [0, 1, 2, 3];
        for _ in 0..4 {
            cells = cells.map(next_split_cell);
        }
        assert_eq!(cells, [0, 1, 2, 3]);
    }

    #[test]
    fn swing_arcs_inward_and_settles_on_the_next_corner() {
        let start = swing_position((0.0, 0.0), (683.0, 0.0), 0.0);
        assert_eq!(start, (0.0, 0.0, 1.0));
        let middle = swing_position((0.0, 0.0), (683.0, 0.0), 0.5);
        assert!(middle.1 > 30.0, "top edge swings toward the center");
        assert!(middle.2 < 1.0, "window breathes smaller mid-swing");
        let end = swing_position((0.0, 0.0), (683.0, 0.0), 1.0);
        assert_eq!(end, (683.0, 0.0, 1.0));
        let down = swing_position((683.0, 0.0), (683.0, 384.0), 0.5);
        assert!(down.0 < 683.0, "right edge swings toward the center");
    }

}
