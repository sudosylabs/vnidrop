use super::*;
use serde_json::json;

struct NoopSink;

impl CoreEventSink for NoopSink {
    fn on_event(&self, _: CoreEvent) {}
}

#[tokio::test]
async fn a_full_progress_queue_preserves_lifecycle_and_error_events() {
    let temp = tempfile::tempdir().unwrap();
    let repository = Repository::open(temp.path()).await.unwrap();
    let hub = EventHub::start(repository.clone(), Arc::new(NoopSink), 1, 20);

    // The current-thread runtime cannot poll persistence until this task yields.
    hub.emit_transfer(7, "receive", "export", "progress", json!({"exported": 1}));
    hub.emit_transfer(7, "receive", "export", "progress", json!({"exported": 2}));
    hub.emit_transfer(7, "receive", "lifecycle", "done", json!({}));
    hub.emit_transfer(8, "receive", "error", "failed", json!({}));
    hub.emit_endpoint("targeted_transfer", "completed", json!({}));
    hub.flush().await;

    let events = repository.list_events(None, 20).await.unwrap();
    let kinds = events
        .iter()
        .map(|event| event.kind.as_str())
        .collect::<Vec<_>>();
    assert_eq!(kinds, ["completed", "failed", "done", "progress"]);
    hub.shutdown().await;
}

#[test]
fn progress_sampling_is_local_and_preserves_final_offsets() {
    let mut first = ProgressSampler::default();
    let mut other = ProgressSampler::default();
    assert!(first.due(false));
    assert!(!first.due(false));
    assert!(other.due(false));
    assert!(first.due(true));
}

#[tokio::test]
async fn bulk_progress_cannot_evict_approval_history() {
    let temp = tempfile::tempdir().unwrap();
    let repository = Repository::open(temp.path()).await.unwrap();
    let hub = EventHub::start(repository.clone(), Arc::new(NoopSink), 8, 8);
    hub.emit_transfer(1, "send", "approval", "receiver-requested", json!({}));
    hub.flush().await;
    for offset in 0..1024 {
        hub.emit_transfer(
            2,
            "receive",
            "download",
            "progress",
            json!({"downloaded":offset}),
        );
    }
    hub.flush().await;
    let events = repository.list_events(None, 8).await.unwrap();
    assert!(events.iter().any(|e| e.kind == "receiver-requested"));
    assert_eq!(events.iter().filter(|e| e.kind == "progress").count(), 2);
    hub.shutdown().await;
}
