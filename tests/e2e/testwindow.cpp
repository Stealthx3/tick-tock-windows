// SPDX-FileCopyrightText: Tick-Tock contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// windows-test-window <title> <app id> <log file>: a plain window for the
// end-to-end tests. Windows started with the same app id belong to one app
// (its desktop file name), so the overview groups them. It appends
// "<title> active", "<title> inactive" and "<title> closed" to the log file.

#include <QFile>
#include <QGuiApplication>
#include <QPainter>
#include <QRasterWindow>

class TestWindow : public QRasterWindow
{
public:
    TestWindow(const QString &title, const QString &log)
        : m_log(log)
    {
        setTitle(title);
        resize(420, 300);
        connect(this, &QWindow::activeChanged, this, [this] {
            write(isActive() ? QStringLiteral(" active") : QStringLiteral(" inactive"));
            update();
        });
    }

    void write(const QString &what)
    {
        QFile f(m_log);
        if (f.open(QIODevice::Append)) {
            f.write((title() + what + QLatin1Char('\n')).toUtf8());
        }
    }

protected:
    void paintEvent(QPaintEvent *) override
    {
        QPainter(this).fillRect(QRect(QPoint(), size()), isActive() ? Qt::darkCyan : Qt::gray);
    }
    bool event(QEvent *e) override
    {
        if (e->type() == QEvent::Close) {
            write(QStringLiteral(" closed"));
        }
        return QRasterWindow::event(e);
    }

private:
    QString m_log;
};

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    if (argc < 4) {
        return 2;
    }
    QGuiApplication::setDesktopFileName(QString::fromLocal8Bit(argv[2]));
    TestWindow w(QString::fromLocal8Bit(argv[1]), QString::fromLocal8Bit(argv[3]));
    w.show();
    return app.exec();
}
