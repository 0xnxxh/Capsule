FROM alpine:3.22

RUN apk add --no-cache openssh-server shadow socat \
    && adduser -D -s /bin/sh hostlight \
    && mkdir -p /home/hostlight/.ssh /run/sshd \
    && chown -R hostlight:hostlight /home/hostlight/.ssh \
    && chmod 700 /home/hostlight/.ssh

COPY entrypoint.sh /entrypoint.sh
RUN chmod 755 /entrypoint.sh

EXPOSE 22
ENTRYPOINT ["/entrypoint.sh"]
