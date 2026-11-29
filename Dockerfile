FROM eclipse-temurin:21-jdk-noble

ARG FLUTTER_VERSION=3.50.0
ARG ANDROID_CMDLINE_TOOLS_VERSION=15859902

ENV ANDROID_HOME=/opt/android-sdk
ENV PATH="/opt/flutter/bin:${ANDROID_HOME}/cmdline-tools/latest/bin:${ANDROID_HOME}/platform-tools:${PATH}"
ENV CI=true

RUN apt-get update && apt-get install -y --no-install-recommends \
    curl git unzip xz-utils zip libglu1-mesa \
    && rm -rf /var/lib/apt/lists/*

RUN git clone --depth 1 --branch "${FLUTTER_VERSION}" https://github.com/flutter/flutter.git /opt/flutter \
    && flutter precache --android

RUN mkdir -p "${ANDROID_HOME}/cmdline-tools" \
    && curl -fsSL "https://dl.google.com/android/repository/commandlinetools-linux-${ANDROID_CMDLINE_TOOLS_VERSION}_latest.zip" -o /tmp/cmdline-tools.zip \
    && unzip -q /tmp/cmdline-tools.zip -d /tmp \
    && mv /tmp/cmdline-tools "${ANDROID_HOME}/cmdline-tools/latest" \
    && rm /tmp/cmdline-tools.zip

RUN yes | sdkmanager --licenses
RUN sdkmanager \
    "platforms;android-37.0" \
    "platforms;android-36" \
    "build-tools;36.0.0" \
    "platform-tools" \
    "ndk;28.2.13676358" \
    "ndk;27.2.12479018" \
    "cmake;3.22.1"

WORKDIR /workspace

CMD ["bash", "-euo", "pipefail", "-c", "git -c safe.directory=/home/source -C /home/source archive HEAD | tar -xf -; cd flutter; flutter pub get --enforce-lockfile; flutter build apk --debug --no-pub --target-platform android-arm64,android-x64; mkdir -p /home/source/build-artifacts; cp build/app/outputs/flutter-apk/app-debug.apk /home/source/build-artifacts/"]
