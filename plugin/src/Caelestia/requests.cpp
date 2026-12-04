#include "requests.hpp"

#include <qdir.h>
#include <qfileinfo.h>
#include <qjsvalue.h>
#include <qjsvalueiterator.h>
#include <qloggingcategory.h>
#include <qnetworkaccessmanager.h>
#include <qnetworkcookiejar.h>
#include <qnetworkreply.h>
#include <qnetworkrequest.h>
#include <qqmlengine.h>
#include <qsavefile.h>
#include <qvariant.h>

namespace {

Q_LOGGING_CATEGORY(lcRequests, "caelestia.requests", QtInfoMsg)

} // namespace

namespace caelestia {

using Qt::StringLiterals::operator""_s;
using Qt::StringLiterals::operator""_ba;

namespace {

QVariantMap responseMetadata(const QNetworkReply* reply) {
    QVariantMap headers;

    for (const auto& [name, value] : reply->rawHeaderPairs()) {
        headers.insert(QString::fromLatin1(name).toLower(), QString::fromLatin1(value));
    }

    return {
        { u"statusCode"_s, reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() },
        { u"headers"_s, headers },
    };
}

} // namespace

Requests::Requests(QObject* parent)
    : QObject(parent)
    , m_manager(new QNetworkAccessManager(this)) {}

void Requests::get(const QUrl& url, const QJSValue& onSuccess, const QJSValue& onError, const QJSValue& headers) const {
    if (!onSuccess.isCallable()) {
        qCWarning(lcRequests) << "get: onSuccess is not callable";
        return;
    }

    QNetworkRequest request(url);
    request.setTransferTimeout(15000);
    // Work around Qt 6.12 HTTP/2 QHttp2Stream::handleHEADERS segfault
    request.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    request.setRawHeader("Cache-Control"_ba, "no-cache, no-store"_ba);
    request.setRawHeader("Pragma"_ba, "no-cache"_ba);
    request.setRawHeader("Connection"_ba, "close"_ba);

    if (headers.isObject()) {
        QJSValueIterator it(headers);
        while (it.hasNext()) {
            it.next();
            request.setRawHeader(it.name().toUtf8(), it.value().toString().toUtf8());
        }
    }

    auto* reply = m_manager->get(request);

    QObject::connect(reply, &QNetworkReply::finished, this, [this, reply, onSuccess, onError] {
        const QString body = QString::fromUtf8(reply->readAll());

        QJSValue metadata;
        if (auto* engine = qmlEngine(this))
            metadata = engine->toScriptValue(responseMetadata(reply));

        if (reply->error() == QNetworkReply::NoError) {
            onSuccess.call({ body, metadata });
        } else if (onError.isCallable()) {
            onError.call({ reply->errorString(), metadata });
        } else {
            qCWarning(lcRequests) << "get: request failed with error" << reply->errorString();
        }

        reply->deleteLater();
    });
}

void Requests::download(
    const QUrl& url, const QString& destPath, const QJSValue& onSuccess, const QJSValue& onError) const {
    if (!url.isValid() || destPath.isEmpty()) {
        if (onError.isCallable())
            onError.call({ u"Invalid URL or destination path"_s });
        return;
    }

    const QFileInfo fi(destPath);
    if (fi.exists() && fi.size() > 0) {
        if (onSuccess.isCallable())
            onSuccess.call({ destPath });
        return;
    }

    QNetworkRequest request(url);
    request.setTransferTimeout(15000);
    // Work around Qt 6.12 HTTP/2 QHttp2Stream::handleHEADERS segfault
    request.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    request.setRawHeader("Connection"_ba, "close"_ba);

    auto* reply = m_manager->get(request);

    QObject::connect(reply, &QNetworkReply::finished, this, [reply, destPath, onSuccess, onError] {
        if (reply->error() == QNetworkReply::NoError) {
            const QByteArray data = reply->readAll();
            const QFileInfo outInfo(destPath);
            QDir().mkpath(outInfo.absolutePath());

            QSaveFile file(destPath);
            if (!data.isEmpty() && file.open(QIODevice::WriteOnly) && file.write(data) == data.size() && file.commit()) {
                if (onSuccess.isCallable())
                    onSuccess.call({ destPath });
            } else {
                file.cancelWriting();
                if (onError.isCallable())
                    onError.call({ u"Failed to write downloaded file"_s });
                else
                    qCWarning(lcRequests) << "download: failed to write" << destPath;
            }
        } else if (onError.isCallable()) {
            onError.call({ reply->errorString() });
        } else {
            qCWarning(lcRequests) << "download: request failed with error" << reply->errorString();
        }

        reply->deleteLater();
    });
}

void Requests::resetCookies() const {
    m_manager->setCookieJar(new QNetworkCookieJar(m_manager));
}

} // namespace caelestia
