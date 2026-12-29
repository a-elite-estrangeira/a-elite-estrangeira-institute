pub(crate) const MAX_EXTERNAL_TABS: usize = 4;
#[allow(dead_code)]
pub(crate) const MAX_INTERNAL_TABS: usize = 1;
#[allow(dead_code)]
pub(crate) const MAX_TABS: usize = MAX_EXTERNAL_TABS + MAX_INTERNAL_TABS;
pub(crate) const MISSION_CORE: &str = "mission";
pub(crate) const MISSION_SESSION: &str = "mission-core";
#[allow(dead_code)]
pub(crate) const DANCE_PERIOD_MS: u64 = 4_000;
const CELL_ASPECT: f64 = 1.6;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum TabKind {
    External,
    Internal,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct MissionTab {
    pub(crate) id: String,
    pub(crate) kind: TabKind,
    pub(crate) slot: usize,
    pub(crate) url: String,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct GridCell {
    pub(crate) index: usize,
    pub(crate) row: usize,
    pub(crate) col: usize,
    pub(crate) x: f64,
    pub(crate) y: f64,
    pub(crate) width: f64,
    pub(crate) height: f64,
}

#[derive(Default)]
pub(crate) struct MissionTabs {
    tabs: Vec<MissionTab>,
}

impl MissionTabs {
    pub(crate) fn open(
        &mut self,
        id: &str,
        kind: TabKind,
        url: &str,
        core: &str,
        session: &str,
    ) -> Result<MissionTab, &'static str> {
        if id.trim().is_empty() {
            return Err("invalid_tab");
        }
        if core != MISSION_CORE {
            return Err("core_mismatch");
        }
        if session != MISSION_SESSION {
            return Err("session_mismatch");
        }
        if let Some(existing) = self.tabs.iter().find(|tab| tab.id == id).cloned() {
            if existing.kind == kind {
                let tab = self.tabs.iter_mut().find(|tab| tab.id == id).unwrap();
                tab.url = url.to_string();
                return Ok(tab.clone());
            }
            let slot = self.free_slot(kind, Some(id)).ok_or("kind_full")?;
            let tab = self.tabs.iter_mut().find(|tab| tab.id == id).unwrap();
            tab.kind = kind;
            tab.slot = slot;
            tab.url = url.to_string();
            let tab = tab.clone();
            self.sort();
            return Ok(tab);
        }
        let slot = self.free_slot(kind, None).ok_or("kind_full")?;
        let tab = MissionTab {
            id: id.to_string(),
            kind,
            slot,
            url: url.to_string(),
        };
        self.tabs.push(tab.clone());
        self.sort();
        Ok(tab)
    }

    #[allow(dead_code)]
    pub(crate) fn close(&mut self, id: &str) -> Result<(), &'static str> {
        let before = self.tabs.len();
        self.tabs.retain(|tab| tab.id != id);
        if self.tabs.len() == before {
            Err("not_found")
        } else {
            Ok(())
        }
    }

    pub(crate) fn tabs(&self) -> &[MissionTab] {
        &self.tabs
    }

    #[allow(dead_code)]
    pub(crate) fn next_relay_target(&self, from_id: &str) -> Option<&MissionTab> {
        let index = self.tabs.iter().position(|tab| tab.id == from_id)?;
        if self.tabs.len() < 2 {
            return None;
        }
        Some(&self.tabs[(index + 1) % self.tabs.len()])
    }

    fn free_slot(&self, kind: TabKind, except_id: Option<&str>) -> Option<usize> {
        let max = match kind {
            TabKind::External => MAX_EXTERNAL_TABS,
            TabKind::Internal => MAX_INTERNAL_TABS,
        };
        (1..=max).find(|slot| {
            !self.tabs.iter().any(|tab| {
                tab.kind == kind && tab.slot == *slot && Some(tab.id.as_str()) != except_id
            })
        })
    }

    fn sort(&mut self) {
        self.tabs.sort_by_key(|tab| {
            (
                match tab.kind {
                    TabKind::External => 0,
                    TabKind::Internal => 1,
                },
                tab.slot,
            )
        });
    }
}

pub(crate) fn grid_layout(count: usize, width: f64, height: f64, gap: f64) -> Vec<GridCell> {
    if count == 0 || width <= 0.0 || height <= 0.0 || gap < 0.0 {
        return Vec::new();
    }
    let cols = (1..=count)
        .min_by(|a, b| {
            grid_cost(count, *a, width, height, gap)
                .partial_cmp(&grid_cost(count, *b, width, height, gap))
                .unwrap_or(std::cmp::Ordering::Equal)
        })
        .unwrap_or(1);
    let rows = count.div_ceil(cols);
    let cell_width = (width - gap * (cols + 1) as f64) / cols as f64;
    let cell_height = (height - gap * (rows + 1) as f64) / rows as f64;
    (0..count)
        .map(|index| {
            let row = index / cols;
            let col = index % cols;
            let in_row = cols.min(count - row * cols);
            let row_width = in_row as f64 * cell_width + (in_row - 1) as f64 * gap;
            GridCell {
                index,
                row,
                col,
                x: (width - row_width) / 2.0 + col as f64 * (cell_width + gap),
                y: gap + row as f64 * (cell_height + gap),
                width: cell_width,
                height: cell_height,
            }
        })
        .collect()
}

fn grid_cost(count: usize, cols: usize, width: f64, height: f64, gap: f64) -> f64 {
    let rows = count.div_ceil(cols);
    let cell_width = (width - gap * (cols + 1) as f64) / cols as f64;
    let cell_height = (height - gap * (rows + 1) as f64) / rows as f64;
    let aspect = if cell_height > 0.0 {
        cell_width / cell_height
    } else {
        0.0
    };
    let waste = (cols * rows - count) as f64 / (cols * rows) as f64;
    (aspect.max(0.01) / CELL_ASPECT).ln().abs() + waste * 0.25
}

#[allow(dead_code)]
pub(crate) fn dance_phase(now_ms: u64, period_ms: u64, index: usize, count: usize) -> f64 {
    if period_ms == 0 || count == 0 {
        return 0.0;
    }
    let phase = now_ms as f64 / period_ms as f64 + index as f64 / count as f64;
    phase - phase.floor()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn open_five() -> MissionTabs {
        let mut tabs = MissionTabs::default();
        for slot in 1..=4 {
            let tab = tabs
                .open(
                    &format!("external-{slot}"),
                    TabKind::External,
                    "https://muse.ai",
                    MISSION_CORE,
                    MISSION_SESSION,
                )
                .unwrap();
            assert_eq!(tab.slot, slot);
        }
        tabs.open(
            "internal",
            TabKind::Internal,
            "https://muse.ai",
            MISSION_CORE,
            MISSION_SESSION,
        )
        .unwrap();
        tabs
    }

    #[test]
    fn four_external_plus_one_internal_and_no_sixth() {
        let mut tabs = open_five();
        assert_eq!(tabs.tabs().len(), MAX_TABS);
        assert_eq!(tabs.tabs()[4].id, "internal");
        assert_eq!(
            tabs.open("external-5", TabKind::External, "", MISSION_CORE, MISSION_SESSION),
            Err("kind_full")
        );
        assert_eq!(
            tabs.open("internal-2", TabKind::Internal, "", MISSION_CORE, MISSION_SESSION),
            Err("kind_full")
        );
    }

    #[test]
    fn another_core_or_session_never_opens_a_second_browser() {
        let mut tabs = MissionTabs::default();
        assert_eq!(
            tabs.open("external-1", TabKind::External, "", "other", MISSION_SESSION),
            Err("core_mismatch")
        );
        assert_eq!(
            tabs.open("external-1", TabKind::External, "", MISSION_CORE, "other"),
            Err("session_mismatch")
        );
        assert!(tabs.tabs().is_empty());
    }

    #[test]
    fn reopening_converges_and_moving_sides_keeps_identity() {
        let mut tabs = MissionTabs::default();
        let first = tabs
            .open("chat-a", TabKind::External, "https://muse.ai", MISSION_CORE, MISSION_SESSION)
            .unwrap();
        let again = tabs
            .open("chat-a", TabKind::External, "https://muse.ai", MISSION_CORE, MISSION_SESSION)
            .unwrap();
        assert_eq!(again.slot, first.slot);
        assert_eq!(tabs.tabs().len(), 1);
        let moved = tabs
            .open("chat-a", TabKind::Internal, "https://muse.ai", MISSION_CORE, MISSION_SESSION)
            .unwrap();
        assert_eq!(moved.kind, TabKind::Internal);
        assert_eq!(tabs.tabs().len(), 1);
        assert_eq!(tabs.close("chat-a"), Ok(()));
        assert_eq!(tabs.close("chat-a"), Err("not_found"));
    }

    #[test]
    fn relay_target_walks_the_ring_and_returns() {
        let tabs = open_five();
        let mut current = "external-1".to_string();
        let mut visited = Vec::new();
        for _ in 0..5 {
            current = tabs.next_relay_target(&current).unwrap().id.clone();
            visited.push(current.clone());
        }
        assert_eq!(
            visited,
            ["external-2", "external-3", "external-4", "internal", "external-1"]
        );
    }

    #[test]
    fn grid_keeps_five_equal_cells_inside_without_overlap() {
        let cells = grid_layout(5, 1920.0, 1080.0, 8.0);
        assert_eq!(cells.len(), 5);
        assert!(cells.iter().all(|cell| cell.width == cells[0].width));
        assert!(cells.iter().all(|cell| cell.height == cells[0].height));
        for cell in &cells {
            assert!(cell.x >= 0.0 && cell.y >= 0.0);
            assert!(cell.x + cell.width <= 1920.0);
            assert!(cell.y + cell.height <= 1080.0);
        }
        for a in &cells {
            for b in &cells {
                if a.index < b.index {
                    let overlap = a.x < b.x + b.width
                        && b.x < a.x + a.width
                        && a.y < b.y + b.height
                        && b.y < a.y + a.height;
                    assert!(!overlap);
                }
            }
        }
        assert!(grid_layout(0, 1920.0, 1080.0, 8.0).is_empty());
        assert!(grid_layout(5, 0.0, 1080.0, 8.0).is_empty());
    }

    #[test]
    fn dance_rotates_together_on_one_clock() {
        let phases: Vec<f64> = (0..5).map(|index| dance_phase(1_000, DANCE_PERIOD_MS, index, 5)).collect();
        let later: Vec<f64> = (0..5)
            .map(|index| dance_phase(1_000 + DANCE_PERIOD_MS, DANCE_PERIOD_MS, index, 5))
            .collect();
        for (phase, later_phase) in phases.iter().zip(later.iter()) {
            assert!((phase - later_phase).abs() < 1e-9);
        }
        for index in 0..4 {
            let stepped = dance_phase(1_800, DANCE_PERIOD_MS, index, 5);
            assert!((stepped - phases[index + 1]).abs() < 1e-9);
        }
    }
}
