"""Contract 3 (settled 2 Dec, R1–R6) and the push-token half of contract 4. The app calls these with
`Authorization: Bearer <Firebase ID token>`; role and shop come from the membership row (D24).
"""
from typing import Annotated

from pydantic import ConfigDict, Field, StringConstraints

from app.schemas.common import Language, Role, Strict


PersonName = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=40),
    Field(description="The person's own name, as they typed it. Spaces at either end are dropped."),
]


class Me(Strict):
    user_id: str
    name: str | None = Field(
        description="Null until the person gives it: the app then asks once (PUT /me). "
        "A Google sign-in fills it from the Google account on the first call.",
    )
    role: Role
    shop_id: str
    shop_name: str
    shop_code: str | None = Field(default=None, description="Owners only: the code helpers type to join.")


class NameIn(Strict):
    model_config = ConfigDict(json_schema_extra={"examples": [{"name": "Ramu"}]})

    name: PersonName


class JoinIn(Strict):
    model_config = ConfigDict(json_schema_extra={"examples": [{"code": "K7M2QX"}]})

    code: Annotated[
        str,
        Field(
            min_length=1,
            max_length=20,
            description="6 capital letters and digits. Spaces and case are ignored, as the app's ShopCode.normalize does.",
        ),
    ]


class JoinOut(Strict):
    shop_id: str
    shop_name: str
    role: Role = "helper"


class CreateShopIn(Strict):
    model_config = ConfigDict(json_schema_extra={"examples": [{"name": "Gupta General Store"}]})

    name: Annotated[
        str,
        StringConstraints(strip_whitespace=True, min_length=1, max_length=40),
        Field(description="The shop's name, as typed. Spaces at either end are dropped; 1 to 40 characters."),
    ]


class CreateShopOut(Strict):
    shop_id: str
    shop_name: str
    code: str = Field(description="6 capital letters and digits: what helpers type to join. GET /me shows it too.")
    role: Role = "owner"


class TokenIn(Strict):
    model_config = ConfigDict(json_schema_extra={"examples": [{"language": "hi"}]})

    language: Language


class TokenOut(Strict):
    url: str = Field(description="LiveKit Cloud, wss://.")
    token: str = Field(description="10-minute LiveKit access token for one new room. Never logged.")
    room: str = Field(description="vv-<shop_id>-<user_id>-<6 random characters> (R3).")


class DeviceIn(Strict):
    model_config = ConfigDict(json_schema_extra={"examples": [{"fcm_token": "fcm-token-from-the-phone"}]})

    fcm_token: Annotated[str, Field(min_length=1, max_length=4096)]
