/*

    File: tdiskop.c

    Copyright (C) 2008 Christophe GRENIER <grenier@cgsecurity.org>
  
    This software is free software; you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation; either version 2 of the License, or
    (at your option) any later version.
  
    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.
  
    You should have received a copy of the GNU General Public License along
    with this program; if not, write the Free Software Foundation, Inc., 51
    Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.

 */
#ifdef HAVE_CONFIG_H
#include <config.h>
#endif
 
#include <stdio.h>
#ifdef HAVE_STRING_H
#include <string.h>
#endif
#include "types.h"
#include "common.h"
#include "intrf.h"
#include "godmode.h"
#include "fnctdsk.h"
#include "adv.h"
#include "recovery_messages.h"
#include "log.h"
#include "hdaccess.h"
#include "toptions.h"
#include "tanalyse.h"
#include "tmbrcode.h"
#include "tdelete.h"
#include "tdiskop.h"
#include "geometry.h"

extern const arch_fnct_t arch_none;

static int menu_disk_cli(disk_t *disk_car, const int verbose,int dump_ind, const int saveheader, char **current_cmd)
{
  int align=1;
  int ask_part_order=0;
  unsigned int expert=0;
  while(1)
  {
    skip_comma_in_command(current_cmd);
    if(check_command(current_cmd,"analyze",7)==0 || check_command(current_cmd,"analyse",7)==0)
    {
      list_part_t *list_part;
      list_part=interface_analyse(disk_car, verbose, saveheader, current_cmd);
      interface_recovery(disk_car, list_part, verbose, dump_ind, align, ask_part_order, expert, current_cmd);
      part_free_list(list_part);
    }
    else if(check_command(current_cmd,"geometry,",9)==0)
    {
      change_geometry_cli(disk_car, current_cmd);
    }
    else if(check_command(current_cmd,"advanced",8)==0)
    {
      interface_adv(disk_car, verbose, dump_ind, expert,current_cmd);
    }
    else if(check_command(current_cmd,"options,",8)==0)
    {
      interface_options(&dump_ind, &align, &expert,current_cmd);
    }
    else if(check_command(current_cmd,"delete",6)==0)
    {
      if(ask_confirmation("Clear partition table?"))
        write_clean_table(disk_car);
    }
    else if(check_command(current_cmd,"mbr_code",8)==0)
    {
      if(ask_confirmation("Write new MBR code?"))
        write_MBR_code(disk_car);
    }
    else
    {
      return 0;
    }
  }
}

int menu_disk(disk_t *disk_car, const int verbose,int dump_ind, const int saveheader, char **current_cmd)
{
  if(*current_cmd!=NULL)
    return menu_disk_cli(disk_car, verbose, dump_ind, saveheader, current_cmd);
  return 0;
}
