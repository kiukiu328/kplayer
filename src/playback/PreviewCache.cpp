#include "PreviewCache.h"

#include <QBuffer>
#include <QElapsedTimer>
#include <QPainter>
#include <QScopeGuard>

#include <mpv/client.h>
#include <mpv/render.h>

#include <algorithm>
#include <climits>
#include <cmath>
#include <iterator>
#include <memory>
#include <utility>

namespace {
constexpr qsizetype cacheBudget = 64 * 1024 * 1024;

class PreviewCacheWorker : public QThread
{
    Q_OBJECT
public:
    PreviewCacheWorker(QUrl source, double duration, QObject *parent)
        : QThread(parent), m_source(std::move(source)), m_duration(duration) {}

signals:
    void captured(int minute, const QByteArray &png);

protected:
    void run() override
    {
        std::unique_ptr<mpv_handle, decltype(&mpv_terminate_destroy)>
            mpv(mpv_create(), mpv_terminate_destroy);
        if (!mpv || isInterruptionRequested())
            return;
        for (const auto &[name, value] : {
                 std::pair{"vo", "libmpv"}, std::pair{"terminal", "no"},
                 std::pair{"config", "no"}, std::pair{"load-scripts", "no"},
                 std::pair{"aid", "no"}, std::pair{"sid", "no"},
                 std::pair{"audio-display", "no"}, std::pair{"osd-level", "0"},
                 std::pair{"pause", "yes"}, std::pair{"keep-open", "yes"},
                 std::pair{"idle", "yes"}, std::pair{"cache", "no"},
                 std::pair{"demuxer-readahead-secs", "0"},
                 std::pair{"vd-lavc-threads", "1"}, std::pair{"network-timeout", "5"}}) {
            if (mpv_set_option_string(mpv.get(), name, value) < 0)
                return;
        }
        if (mpv_initialize(mpv.get()) < 0)
            return;
        mpv_observe_property(mpv.get(), 0, "video-params/w", MPV_FORMAT_INT64);
        mpv_render_context *context = nullptr;
        mpv_render_param init[] = {
            {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_SW)},
            {MPV_RENDER_PARAM_INVALID, nullptr}
        };
        if (mpv_render_context_create(&context, mpv.get(), init) < 0)
            return;
        const auto freeContext = qScopeGuard([&] { mpv_render_context_free(context); });

        // Async commands and event polling are safe on this render thread. No
        // synchronous core requests are made until the render context is freed.
        const QByteArray path = (m_source.isLocalFile() ? m_source.toLocalFile()
                                                       : m_source.toString()).toUtf8();
        const char *load[] = {"loadfile", path.constData(), "replace", nullptr};
        if (mpv_command_async(mpv.get(), 0, load) < 0)
            return;

        QImage image(216, 122, QImage::Format_RGBX8888);
        int size[] = {image.width(), image.height()};
        size_t stride = image.bytesPerLine();
        mpv_render_param target[] = {
            {MPV_RENDER_PARAM_SW_SIZE, size},
            {MPV_RENDER_PARAM_SW_FORMAT, const_cast<char *>("rgb0")},
            {MPV_RENDER_PARAM_SW_STRIDE, &stride},
            {MPV_RENDER_PARAM_SW_POINTER, image.bits()},
            {MPV_RENDER_PARAM_INVALID, nullptr}
        };
        bool loaded = false;
        bool hasVideo = false;
        bool seeking = false;
        bool seekStarted = false;
        bool capture = false;
        int minute = 0;
        qsizetype bytes = 0;
        QElapsedTimer deadline;
        deadline.start();
        QElapsedTimer spacing;
        while (!isInterruptionRequested() && deadline.elapsed() < 15000) {
            const auto *event = mpv_wait_event(mpv.get(), 0);
            switch (event->event_id) {
            case MPV_EVENT_FILE_LOADED:
                loaded = true;
                break;
            case MPV_EVENT_PROPERTY_CHANGE: {
                const auto *property = static_cast<mpv_event_property *>(event->data);
                hasVideo = property->data && property->format == MPV_FORMAT_INT64
                    && *static_cast<int64_t *>(property->data) > 0;
                break;
            }
            case MPV_EVENT_SEEK:
                if (seeking)
                    seekStarted = true;
                break;
            case MPV_EVENT_PLAYBACK_RESTART:
                if (seeking && seekStarted && hasVideo)
                    capture = true;
                break;
            case MPV_EVENT_COMMAND_REPLY:
                if (event->error < 0)
                    return;
                break;
            case MPV_EVENT_END_FILE:
            case MPV_EVENT_SHUTDOWN:
                return;
            default:
                break;
            }
            const auto updates = mpv_render_context_update(context);
            if (capture || (updates & MPV_RENDER_UPDATE_FRAME)) {
                if (mpv_render_context_render(context, target) < 0)
                    return;
            }
            if (capture) {
                QByteArray png;
                QBuffer buffer(&png);
                buffer.open(QIODevice::WriteOnly);
                if (!image.save(&buffer, "PNG") || bytes + png.size() > cacheBudget)
                    return;
                bytes += png.size();
                emit captured(minute, png);
                ++minute;
                if (minute * 60.0 >= m_duration)
                    return;
                seeking = false;
                capture = false;
                spacing.start();
            }
            if (loaded && hasVideo && !seeking
                && (!spacing.isValid() || spacing.elapsed() >= 100)) {
                const QByteArray seconds = QByteArray::number(minute * 60.0, 'f', 3);
                const char *seek[] = {"seek", seconds.constData(), "absolute+exact", nullptr};
                if (mpv_command_async(mpv.get(), 0, seek) < 0)
                    return;
                seeking = true;
                seekStarted = false;
                deadline.restart();
            }
            if (event->event_id == MPV_EVENT_NONE)
                msleep(10);
        }
    }

private:
    QUrl m_source;
    double m_duration;
};
}

PreviewCache::PreviewCache(QQuickItem *parent) : QQuickPaintedItem(parent) {}

PreviewCache::~PreviewCache()
{
    // Old workers may still be retiring after a source change.
    const auto workers = findChildren<PreviewCacheWorker *>();
    for (auto *worker : workers)
        worker->requestInterruption();
    for (auto *worker : workers)
        worker->wait();
}

void PreviewCache::setSource(const QUrl &source)
{
    if (m_source == source)
        return;
    m_source = source;
    reset();
    emit sourceChanged();
    QMetaObject::invokeMethod(this, &PreviewCache::start, Qt::QueuedConnection);
}

void PreviewCache::setPreloadEnabled(bool enabled)
{
    if (m_enabled == enabled)
        return;
    m_enabled = enabled;
    reset();
    emit preloadEnabledChanged();
    QMetaObject::invokeMethod(this, &PreviewCache::start, Qt::QueuedConnection);
}

void PreviewCache::setDuration(double duration)
{
    if (!std::isfinite(duration) || duration < 0 || m_duration == duration)
        return;
    if (std::ceil(duration / 60) != std::ceil(m_duration / 60))
        reset();
    m_duration = duration;
    emit durationChanged();
    QMetaObject::invokeMethod(this, &PreviewCache::start, Qt::QueuedConnection);
}

void PreviewCache::setPosition(double position)
{
    if (!std::isfinite(position) || m_position == position)
        return;
    m_position = position;
    selectFrame();
    emit positionChanged();
}

void PreviewCache::reset()
{
    ++m_generation;
    if (m_worker)
        m_worker->requestInterruption();
    m_worker = nullptr;
    m_started = false;
    m_frames.clear();
    m_selectedMinute = -1;
    m_image = {};
    emit frameCountChanged();
    emit availableChanged();
    update();
}

void PreviewCache::start()
{
    if (!m_enabled || m_source.isEmpty() || m_duration <= 0 || m_started)
        return;
    m_started = true;
    auto *worker = new PreviewCacheWorker(m_source, m_duration, this);
    m_worker = worker;
    connect(worker, &QThread::finished, worker, &QObject::deleteLater);
    connect(worker, &PreviewCacheWorker::captured, this,
            [this, generation = m_generation](int minute, const QByteArray &png) {
        if (generation != m_generation)
            return;
        m_frames.insert(minute, png);
        selectFrame();
        emit frameCountChanged();
    });
    worker->start(QThread::LowPriority);
}

void PreviewCache::selectFrame()
{
    if (m_frames.isEmpty())
        return;
    // Prefer the nearest available capture, including while preloading is incomplete.
    const double minute = std::max(0.0, m_position) / 60.0;
    auto next = m_frames.lowerBound(int(std::min(std::ceil(minute), double(INT_MAX))));
    if (next == m_frames.end()) {
        --next;
    } else if (next != m_frames.begin()) {
        const auto previous = std::prev(next);
        if (minute - previous.key() <= next.key() - minute)
            next = previous;
    }
    if (m_selectedMinute == next.key())
        return;
    m_selectedMinute = next.key();
    const bool wasAvailable = available();
    m_image = QImage::fromData(next.value(), "PNG");
    if (available() != wasAvailable)
        emit availableChanged();
    update();
}

void PreviewCache::paint(QPainter *painter)
{
    if (!m_image.isNull())
        painter->drawImage(boundingRect(), m_image);
}

#include "PreviewCache.moc"
