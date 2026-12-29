"""Push/pull por entidade, no formato que o app já espera:

POST /api/sync/<entidade>/  {"items": [...]} ->
  {"synced": [client_id...], "errors": [{"client_id":..., "errors":...}],
   "server_versions": [registro que venceu o conflito...]}
GET  /api/sync/<entidade>/?cursor=<cursor> ->
  {"items": [...], "cursor": "...", "has_more": bool}

Conflito: vence a edição mais recente (client_updated_at). Exclusão é
lógica (deleted=true) e viaja como qualquer edição. Nada é apagado de
verdade no servidor, para nenhum dado da loja se perder.
"""
from django.db import transaction
from django.db.models import Q
from django.utils.dateparse import parse_datetime
from rest_framework import status
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView

from .serializers import MODELS, SERIALIZERS, RegisterSerializer

MAX_ITEMS = 500
PAGE_SIZE = 500


class HealthView(APIView):
    permission_classes = [AllowAny]
    authentication_classes = []

    def get(self, request):
        return Response({"status": "ok"})


class MeView(APIView):
    """Quem é a conta do token atual (para o app mostrar a conta logada)."""

    def get(self, request):
        return Response({"username": request.user.username,
                         "email": request.user.email})


class RegisterView(APIView):
    permission_classes = [AllowAny]
    authentication_classes = []

    def post(self, request):
        serializer = RegisterSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return Response({"username": serializer.instance.username},
                        status=status.HTTP_201_CREATED)


def _cursor_of(obj):
    return f"{obj.server_updated_at.isoformat()}|{obj.id}"


class SyncView(APIView):
    def _resolve(self, entity):
        model = MODELS.get(entity)
        if model is None:
            return None, None
        return model, SERIALIZERS[entity]

    def get(self, request, entity):
        model, serializer_cls = self._resolve(entity)
        if model is None:
            return Response({"detail": "Entidade desconhecida."}, status=404)
        qs = model.objects.filter(user=request.user)
        cursor = request.query_params.get("cursor")
        if cursor:
            try:
                stamp, _, pk = cursor.rpartition("|")
                when = parse_datetime(stamp)
                if when is None:
                    raise ValueError
                qs = qs.filter(Q(server_updated_at__gt=when) |
                               Q(server_updated_at=when, id__gt=int(pk)))
            except (ValueError, TypeError):
                return Response({"detail": "Cursor inválido."}, status=400)
        page = list(qs.order_by("server_updated_at", "id")[:PAGE_SIZE + 1])
        has_more = len(page) > PAGE_SIZE
        page = page[:PAGE_SIZE]
        return Response({
            "items": serializer_cls(page, many=True).data,
            "cursor": _cursor_of(page[-1]) if page else cursor,
            "has_more": has_more,
        })

    def post(self, request, entity):
        model, serializer_cls = self._resolve(entity)
        if model is None:
            return Response({"detail": "Entidade desconhecida."}, status=404)
        items = request.data.get("items")
        if not isinstance(items, list) or len(items) > MAX_ITEMS:
            return Response({"detail": f"Envie uma lista 'items' com até {MAX_ITEMS} registros."},
                            status=400)
        synced, errors, server_versions = [], [], []
        with transaction.atomic():
            for item in items:
                client_id = item.get("client_id") if isinstance(item, dict) else None
                if not client_id:
                    errors.append({"client_id": client_id, "errors": "client_id é obrigatório."})
                    continue
                existing = model.objects.filter(user=request.user, client_id=client_id).first()
                incoming_stamp = parse_datetime(str(item.get("client_updated_at") or ""))
                if (existing is not None and existing.client_updated_at is not None
                        and (incoming_stamp is None
                             or existing.client_updated_at > incoming_stamp)):
                    # O servidor tem edição mais nova: ela vence e volta pro aparelho.
                    synced.append(client_id)
                    server_versions.append(serializer_cls(existing).data)
                    continue
                serializer = serializer_cls(existing, data=item)
                if not serializer.is_valid():
                    errors.append({"client_id": client_id, "errors": serializer.errors})
                    continue
                serializer.save(user=request.user)
                synced.append(client_id)
        code = status.HTTP_207_MULTI_STATUS if errors else status.HTTP_200_OK
        return Response({"synced": synced, "errors": errors,
                         "server_versions": server_versions}, status=code)
