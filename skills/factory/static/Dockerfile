# The factory's static base (skills/factory/static in the factory). Written by static.sh: do not
# edit it here, the deploy gate compares it with the factory's copy.
# nginx, one configuration file, and what is under public/. Nothing else from the repository.
FROM nginxinc/nginx-unprivileged:1.30.6-alpine@sha256:f5116ed4606f3eb015dd4a8e28cb9b351476dc0ad4bc6e9f93b19cec130cdf03

# Replaces the stock server block, so this is the only one the server has.
COPY deploy/nginx.conf /etc/nginx/conf.d/default.conf
# /srv/public holds the product's files and no other. The stock files under /usr/share/nginx/html
# are outside it and are never served.
COPY public/ /srv/public/

# A clone made with a strict umask has files only their owner can read, and COPY keeps that mode.
# The server runs as user 101: everyone may read, nobody may write.
USER root
RUN chmod -R a=rX /srv/public && chmod 0444 /etc/nginx/conf.d/default.conf
USER 101

EXPOSE 8080
# Start nginx directly. The base image's entrypoint scripts edit the configuration at start, which
# a read-only root filesystem refuses.
ENTRYPOINT ["nginx", "-g", "daemon off;"]
