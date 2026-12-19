import { Body, Controller, Delete, Get, HttpCode, Param, ParseUUIDPipe, Post } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { CurrentUser } from '../auth/auth.guard';
import type { AuthUser } from '../auth/token-verifier';
import { CreateTrackerDto, TrackerDto } from './trackers.dto';
import { TrackersService } from './trackers.service';

@ApiTags('traceurs')
@ApiBearerAuth()
@Controller('trackers')
export class TrackersController {
  constructor(private readonly trackers: TrackersService) {}

  @Get()
  @ApiOperation({ summary: 'Traceurs que je possède ou que je suis' })
  list(@CurrentUser() user: AuthUser): Promise<TrackerDto[]> {
    return this.trackers.list(user.id);
  }

  @Post()
  @ApiOperation({ summary: 'Ajoute un traceur dont je deviens propriétaire' })
  create(@CurrentUser() user: AuthUser, @Body() dto: CreateTrackerDto): Promise<TrackerDto> {
    return this.trackers.create(user.id, dto);
  }

  @Delete(':id')
  @HttpCode(204)
  @ApiOperation({ summary: 'Retire un traceur et efface ses positions' })
  remove(
    @CurrentUser() user: AuthUser,
    @Param('id', new ParseUUIDPipe()) id: string,
  ): Promise<void> {
    return this.trackers.remove(user.id, id);
  }
}
