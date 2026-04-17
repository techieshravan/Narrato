from fastapi import APIRouter, File, HTTPException, UploadFile

from app.models.schemas import ExtractedContentResponse, UrlExtractRequest
from app.services.chunking import count_words
from app.services.content_extractors import extract_upload, extract_url

router = APIRouter(prefix="/content", tags=["content"])


@router.post("/upload", response_model=ExtractedContentResponse)
async def upload_content(file: UploadFile = File(...)) -> ExtractedContentResponse:
    try:
        content = await file.read()
        extracted = await extract_upload(file.filename or "upload.txt", content, file.content_type)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(status_code=422, detail=f"Could not extract text from file: {exc}") from exc

    if not extracted.text:
        raise HTTPException(status_code=422, detail="No readable text was found in this file.")

    return ExtractedContentResponse(
        title=extracted.title,
        text=extracted.text,
        source_type="upload",
        filename=file.filename,
        content_type=extracted.content_type,
        character_count=len(extracted.text),
        word_count=count_words(extracted.text),
    )


@router.post("/url", response_model=ExtractedContentResponse)
async def extract_url_content(request: UrlExtractRequest) -> ExtractedContentResponse:
    try:
        extracted = await extract_url(request.url)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(status_code=422, detail=f"Could not extract readable text from URL: {exc}") from exc

    if not extracted.text:
        raise HTTPException(status_code=422, detail="No readable text was found at this URL.")

    return ExtractedContentResponse(
        title=extracted.title,
        text=extracted.text,
        source_type="url",
        source_url=request.url,
        content_type=extracted.content_type,
        character_count=len(extracted.text),
        word_count=count_words(extracted.text),
    )
