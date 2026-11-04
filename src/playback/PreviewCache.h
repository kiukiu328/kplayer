#pragma once

#include <QImage>
#include <QMap>
#include <QPointer>
#include <QQuickPaintedItem>
#include <QThread>
#include <QUrl>
#include <QtQml/qqmlregistration.h>

// Minute thumbnails belong to the current source, independently of popup visibility.
class PreviewCache : public QQuickPaintedItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QUrl source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(bool preloadEnabled READ preloadEnabled WRITE setPreloadEnabled NOTIFY preloadEnabledChanged)
    Q_PROPERTY(double duration READ duration WRITE setDuration NOTIFY durationChanged)
    Q_PROPERTY(double position READ position WRITE setPosition NOTIFY positionChanged)
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(int frameCount READ frameCount NOTIFY frameCountChanged)

public:
    explicit PreviewCache(QQuickItem *parent = nullptr);
    ~PreviewCache() override;
    void paint(QPainter *painter) override;
    QUrl source() const { return m_source; }
    void setSource(const QUrl &source);
    bool preloadEnabled() const { return m_enabled; }
    void setPreloadEnabled(bool enabled);
    double duration() const { return m_duration; }
    void setDuration(double duration);
    double position() const { return m_position; }
    void setPosition(double position);
    bool available() const { return !m_image.isNull(); }
    int frameCount() const { return m_frames.size(); }

signals:
    void sourceChanged();
    void preloadEnabledChanged();
    void durationChanged();
    void positionChanged();
    void availableChanged();
    void frameCountChanged();

private:
    void reset();
    void start();
    void selectFrame();
    QUrl m_source;
    bool m_enabled = false;
    bool m_started = false;
    double m_duration = 0;
    double m_position = 0;
    quint64 m_generation = 0;
    QPointer<QThread> m_worker;
    QMap<int, QByteArray> m_frames;
    int m_selectedMinute = -1;
    QImage m_image;
};
