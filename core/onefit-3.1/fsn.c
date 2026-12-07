/*****************************************************************************/
/*            GFITN.C                     */
/*****************************************************************************/
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "globals.h"
#include "fsn.h"
#include "gfit_out.h"
#include "gchi2_vn.h"
#include "gfitoutp.h"

/*****************************************************************************/
/* MINUIT's covariance at the end of the fit, for whoever reads the results  */
/* (OFE-Go's exponent band, say): MNEMAT's external error matrix at full    */
/* precision, with MNSTAT's status, written beside the results file -       */
/* fit.out -> fit.cov, fitN.out -> fitN.cov (minuit.cov without -o). The    */
/* old "Covar=" block of fit.out (zeros, gchi2out.c) is left as it is.      */
/*****************************************************************************/
/* MINUIT (Fortran, double precision, 4-byte integers) */
extern void mnstat_(double *fmin, double *fedm, double *errdef, int *npari, int *nparx, int *istat);
extern void mnemat_(double *emat, int *ndim);
extern struct { int nvarl[2000]; int niofex[2000]; int nexofi[1000]; } mn7inx_; /* MNE=2000, MNI=1000 */
extern struct { int isw[7]; } mn7flg_;

static void write_minuit_cov(void)
{
  static const char *status[] = {"none", "approximate", "forced-positive-definite", "accurate"};
  double fmin, fedm, errdef, *emat;
  int npari, nparx, istat, i, j, e, isw5;
  char *name;
  size_t n;
  FILE *out;

  mnstat_(&fmin, &fedm, &errdef, &npari, &nparx, &istat);
  if (res_output != NULL) {
    n = strlen(res_output);
    name = (char *) malloc(n + 5);
    strcpy(name, res_output);
    if (n > 4 && !strcmp(name + n - 4, ".out")) strcpy(name + n - 4, ".cov");
    else strcat(name, ".cov");
  } else {
    name = (char *) malloc(11);
    strcpy(name, "minuit.cov");
  }
  out = fopen(name, "w");
  if (out == NULL) { fprintf(stderr, "cannot write %s\n", name); free(name); return; }
  if (istat < 0 || istat > 3) istat = 0;
  fprintf(out, "# MINUIT covariance at the end of the fit: the external error matrix (MNEMAT)\n");
  fprintf(out, "# of the variable parameters, already scaled by ERR DEF, in the order listed\n");
  fprintf(out, "# (MINUIT's external parameter numbers and names); status from MNSTAT:\n");
  fprintf(out, "# accurate, forced-positive-definite, approximate or none\n");
  fprintf(out, "status %s\n", status[istat]);
  fprintf(out, "errdef %.17g\n", errdef);
  fprintf(out, "fmin %.17g\n", fmin);
  fprintf(out, "edm %.17g\n", fedm);
  if (istat == 0 || npari < 1 || npari > 1000) {
    fprintf(out, "npar 0\n");
    fclose(out);
    free(name);
    return;
  }
  fprintf(out, "npar %d\n", npari);
  fprintf(out, "params");
  for (i = 0; i < npari; i++) fprintf(out, " %d", mn7inx_.nexofi[i]);
  fprintf(out, "\nnames");
  for (i = 0; i < npari; i++) {
    e = mn7inx_.nexofi[i];
    fprintf(out, " %s", (ParNames != NULL && e >= 1) ? ParNames[e - 1] : "?");
  }
  fprintf(out, "\nmatrix\n");
  emat = (double *) calloc((size_t) npari * npari, sizeof(double));
  /* MNEMAT prints the matrix too at print level >= 1: keep fit.log as it was */
  isw5 = mn7flg_.isw[4];
  mn7flg_.isw[4] = -1;
  mnemat_(emat, &npari);
  mn7flg_.isw[4] = isw5;
  for (i = 0; i < npari; i++) {
    for (j = 0; j < npari; j++) fprintf(out, "%s%.17g", j ? " " : "", emat[i + j * npari]);
    fprintf(out, "\n");
  }
  free(emat);
  fclose(out);
  free(name);
}

/*****************************************************************************/
/*                                                                           */
/*****************************************************************************/
void fcn(int *npar, double g[], double *f, double par[], int *iflag)
// int   *npar,*iflag;
// double   g[],*f,par[];
{
   double  *chis;

   switch(*iflag) {
   case 1:
     break;

   case 3:
     write_minuit_cov();
     gfit_outpg(par);
     gfit_outgraf(par);  /* to generate the graphic files */
     break;

   case 4:
     chis = dvector(1,NT);
     *f = gchi2_vn(par,chis);

     free_dvector(chis,1,NT);
     break;
     
   default:
     break;
   }
}

/*****************************************************************************/
/*                                                                           */
/*****************************************************************************/

