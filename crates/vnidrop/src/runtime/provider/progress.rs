use iroh_blobs::protocol::ChunkRangesSeq;

/// Iroh reports offsets within individual blobs. A new blob closes the
/// previous one, even when its last progress update was coalesced.
#[derive(Default)]
pub(super) struct PayloadCounter {
    previous: u64,
    size: u64,
    ranges: Vec<std::ops::Range<u64>>,
}

impl PayloadCounter {
    pub(super) fn begin(&mut self, index: u64, size: u64, request: &ChunkRangesSeq) {
        self.previous = self.finish();
        self.ranges.clear();
        self.size = size;
        // Collection offset zero is the hash sequence and one is the path list.
        if index < 2 {
            return;
        }
        // BAO ranges use 1 KiB chunks. Sparse resumes skip bytes already
        // present on the receiver, so an absolute end offset is not a count.
        for pair in request[index].boundaries().chunks(2) {
            let start = pair[0].0.saturating_mul(1024);
            let end = pair
                .get(1)
                .map_or(size, |n| n.0.saturating_mul(1024).min(size));
            if start < end {
                self.ranges.push(start..end);
            }
        }
    }

    pub(super) fn is_payload(&self) -> bool {
        !self.ranges.is_empty()
    }

    pub(super) fn advance(&self, offset: u64) -> u64 {
        self.ranges
            .iter()
            .take_while(|r| r.start < offset)
            .fold(self.previous, |sum, r| {
                sum.saturating_add(r.end.min(offset) - r.start)
            })
    }

    pub(super) fn finish(&self) -> u64 {
        self.advance(self.size)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use iroh_blobs::protocol::{ChunkRanges, ChunkRangesExt};

    #[test]
    fn three_files_share_one_request_and_metadata_does_not_count() {
        let mut sent = PayloadCounter::default();
        for (index, size) in [128, 44, 4 << 20, 4 << 20, 4 << 20].into_iter().enumerate() {
            sent.begin(index as u64, size, &ChunkRangesSeq::all());
            if index < 2 {
                assert_eq!(sent.finish(), 0);
            }
        }
        assert_eq!(sent.advance(1024), (8 << 20) + 1024);
        assert_eq!(sent.finish(), 12 << 20);
    }

    #[test]
    fn sparse_resume_counts_only_requested_intervals() {
        let ranges = ChunkRangesSeq::from_ranges([
            ChunkRanges::empty(),
            ChunkRanges::empty(),
            ChunkRanges::chunk(2) | ChunkRanges::chunks(5..),
        ]);
        let mut sent = PayloadCounter::default();
        sent.begin(2, 6000, &ranges);
        assert_eq!(sent.advance(3072), 1024);
        assert_eq!(sent.finish(), 1024 + 880);
    }
}
